// std/os/win32_fs.asm — Layer 2: Dual-Arch Windows Filesystem, Directory Enumeration & Positioned I/O
// Targets: `win64_a64` and `win64_x64`.
// Dependencies: Layer 0 (std/abi/win32.asm) only. Zero hidden mutable globals.
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit wfs.text
//   IAT    -> emit wfs.iat
//   IDT    -> emit wfs.idt
//   .rdata -> emit wfs.rdata

module_version 1, 0, 0

import "../abi/win32.asm" as w32
import "file_metadata.asm" as meta

// Maximum terminated UTF-16 path in a Windows UNICODE_STRING.
_PATH_UNITS = 32768

_FILE_MAP_READ               = 4
_LOCKFILE_FAIL_IMMEDIATELY   = 1
_LOCKFILE_EXCLUSIVE_LOCK     = 2
_FILE_ATTRIBUTE_REPARSE_POINT = 0x400
_DT_DIR                      = 4
_DT_REG                      = 8
_DT_LNK                      = 10

// ---- Pull-based Bounded Iterative DirWalker Structs (identical layout to fs.asm) ----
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
	max_depth:  u32             // +44 (max frames >= 1)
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

struct _Win32WalkFrame, layout=c
	find_h:   u64               // +0  (0 = unopened, -1 = closed, else HANDLE)
	path_len: u32               // +8
	_pad:     u32               // +12
end
assert _Win32WalkFrame.SIZE == 16
assert _Win32WalkFrame.find_h == 0
assert _Win32WalkFrame.path_len == 8

alias fdatasync = flush
alias file_size = handle_size
alias remove = delete
alias unlink = delete

// ============================================================================
// Public Routine Contracts (with // hydro: FFI annotations)
// ============================================================================

// hydro: function open(path: *const u8, access: u32, creation: u32, flags_attr: u32): i64
contract open
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

// hydro: function open_ro(path: *const u8): i64
contract open_ro
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

// hydro: function open_rw_create(path: *const u8): i64
contract open_rw_create
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

// hydro: function open_write_trunc(path: *const u8): i64
contract open_write_trunc
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

// hydro: function close(handle: i64): i64
contract close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function read(handle: i64, dst: *u8, len: usize): isize
contract read
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

// hydro: function write(handle: i64, src: *const u8, len: usize): isize
contract write
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

// hydro: function write_all(handle: i64, src: *const u8, len: usize): isize
contract write_all
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function seek(handle: i64, offset: i64, whence: u32): i64
contract seek
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

// hydro: function flush(handle: i64): i64
contract flush
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function ftruncate(handle: i64, size: u64): i64
contract ftruncate
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 112
	stack_net 0
end

// hydro: function flock(handle: i64, op: u32): i64
contract flock
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function handle_size(handle: i64): i64
contract handle_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 80
	stack_net 0
end

// hydro: function path_file_size(path: *const u8): i64
contract path_file_size
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end

// hydro: function pread(handle: i64, dst: *u8, len: usize, offset: u64): isize
contract pread
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

// hydro: function pwrite(handle: i64, src: *const u8, len: usize, offset: u64): isize
contract pwrite
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

// hydro: function exists(path: *const u8): u64
contract exists
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function is_dir(path: *const u8): i64
contract is_dir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function delete(path: *const u8): i64
contract delete
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function rename(old_path: *const u8, new_path: *const u8): i64
contract rename
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function mkdir(path: *const u8, mode: u32): i64
contract mkdir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function rmdir(path: *const u8): i64
contract rmdir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function getcwd(buf: *u8, size: usize): isize
contract getcwd
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function chdir(path: *const u8): i64
contract chdir
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function get_temp_path(buf: *u8, cap: usize): isize
contract get_temp_path
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function find_first(pattern: *const u8, find_data: *u8): i64
contract find_first
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function find_next(find_h: i64, find_data: *u8): i64
contract find_next
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function find_close(find_h: i64): i64
contract find_close
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function read_file_buf(path: *const u8, dst: *u8, cap: usize): isize
contract read_file_buf
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

// hydro: function write_file_all(path: *const u8, src: *const u8, len: usize): i64
contract write_file_all
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

// hydro: function mmap_file_ro(path: *const u8, max_size: usize): (i64, u64)
contract mmap_file_ro
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end

// hydro: function unmap_file_ro(addr: u64, len: usize): i64
contract unmap_file_ro
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 48
	stack_net 0
end

// hydro: function dir_walk_close(w: *DirWalker)
contract dir_walk_close
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile, abi.lr, flags
	stack_max 96
	stack_net 0
end

if_arch aarch64
	// hydro: function dir_walk_init(w: *DirWalker, root_path: *const u8, scratch: *u8, scratch_cap: usize, max_depth: usize): i64
	contract dir_walk_init
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, x4
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 160
		stack_net 0
	end
elseif_arch x86_64
	// hydro: function dir_walk_init(w: *DirWalker, root_path: *const u8, scratch: *u8, scratch_cap: usize, max_depth: usize): i64
	contract dir_walk_init
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, abi.lr, flags
		stack_max 160
		stack_net 0
	end
end

// hydro: function dir_walk_next(w: *DirWalker, out: *DirWalkEntry): i64
contract dir_walk_next
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 224
	stack_net 0
end

// ============================================================================
// Implementation Region
// ============================================================================
dll_import nt, "ntdll.dll"
	NtCreateFile
	NtQueryObject
end
contract iat_NtCreateFile
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_NtQueryObject
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_MultiByteToWideChar
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_GetFileInformationByHandle
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_GetFileInformationByHandleEx
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_CreateFileW
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_CreateSymbolicLinkW
	callback
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_GetFinalPathNameByHandleW
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_DeviceIoControl
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_LocalAlloc
	callback
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_LocalFree
	callback
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_WideCharToMultiByte
	callback
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract _wide
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end
contract _open_path
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 768
	stack_net 0
end
contract _unix_time
	inputs abi.arg0, abi.arg1
	outputs none
	clobbers abi.volatile, flags
	stack_max 0
	stack_net 0
end
// hydro: function native_stat_at(parent: i64, path: *const u8, flags: u64, out: *meta.FileMetadata): i64
contract native_stat_at
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 832
	stack_net 0
end
// hydro: function native_fstat(handle: i64, out: *meta.FileMetadata): i64
contract native_fstat
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 304
	stack_net 0
end
// hydro: function native_readlink_at(parent: i64, path: *const u8, dest: *u8, capacity: usize): i64
contract native_readlink_at
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 896
	stack_net 0
end
// hydro: function native_symlink_at(target: *const u8, parent: i64, path: *const u8, flags: u64): i64
contract native_symlink_at
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 224
	stack_net 0
end
contract _relative_wide
	inputs abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end

contract native_open
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 768
	stack_net 0
end
contract _handle_info
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 128
	stack_net 0
end
contract native_info
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 256
	stack_net 0
end
contract native_append
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end
contract native_sync_directory
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 160
	stack_net 0
end
contract _error
	inputs none
	outputs abi.ret0
	clobbers abi.volatile, abi.lr, flags
	stack_max 64
	stack_net 0
end

region native_text, exec, align=16
native_open:
	do
		let parent @ abi.arg0, name @ abi.arg1, mode @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0
		let saved @ abi.s0
		t0 = -100
		if parent ~= t0 then
			tail_invoke _open_path
		end
		frame save abi.lr, abi.s0, outargs 64, align 16
			saved := mode
			parent := name
			movi @name, w32.GENERIC_READ | w32.GENERIC_WRITE
			mode = w32.OPEN_EXISTING
			a3 = w32.FILE_ATTRIBUTE_NORMAL
			if saved == 1 then
				mode = w32.CREATE_NEW
			elseif saved == 2 then
				movi @name, w32.GENERIC_READ
				movi @a3, w32.FILE_FLAG_BACKUP_SEMANTICS
			end
			invoke open
			t0 = -1
			if result:32 == t0:32 then
				invoke _error
			end
		end
		ret
	end
// Modes 3 and 4 open either kind for metadata, following or not following the final link.
_relative_wide:
	do
		let parent @ abi.arg0, name @ abi.arg1, mode @ abi.arg2, units @ abi.arg3, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let saved @ abi.s0, selected @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(handle: u64, io: u8[16], object: u8[48], unicode: u8[16]), outargs 96, align 16
			saved := parent
			selected := mode
			units <<= 1
			mem16[stack + frame.unicode] = units
			mem16[stack + frame.unicode + 2] = units
			mem64[stack + frame.unicode + 8] = name
			t0 = 48
			mem32[stack + frame.object] = t0
			mem64[stack + frame.object + 8] = saved
			addr_stack @t1, frame.unicode
			mem64[stack + frame.object + 16] = t1
			t0 = 64
			mem64[stack + frame.object + 24] = t0
			t0 = 0
			mem64[stack + frame.object + 32] = t0
			mem64[stack + frame.object + 40] = t0
			mem64[stack + frame.handle] = t0
			mem64[stack + frame.io] = t0
			mem64[stack + frame.io + 8] = t0
			addr_stack @parent, frame.handle
			movi @name, 0x12019f
			addr_stack @mode, frame.object
			addr_stack @units, frame.io
			t0 = 0
			if_arch x86_64
				mov qword [rsp + 32], 0
				mov qword [rsp + 40], 128
				mov qword [rsp + 48], 7
				mov qword [rsp + 56], 1
				mov qword [rsp + 64], 0x60
				mov qword [rsp + 72], 0
				mov qword [rsp + 80], 0
			elseif_arch aarch64
				mov x4, 0
				mov x5, 128
				mov x6, 7
				mov x7, 1
				mov x8, 0x60
				str x8, [sp]
				str xzr, [sp, 8]
				str xzr, [sp, 16]
			end
			if selected == 1 then
				if_arch x86_64
					mov qword [rsp + 56], 2
				elseif_arch aarch64
					mov x7, 2
				end
			elseif selected == 2 then
				movi @name, 0x120089
				if_arch x86_64
					mov qword [rsp + 40], 0
					mov qword [rsp + 64], 0x21
				elseif_arch aarch64
					mov x5, 0
					mov x8, 0x21
					str x8, [sp]
				end
			elseif selected >=u 3 then
				movi @name, 0x100080
				t0 = 0x20
				if selected == 4 then
					movi @t0, 0x200020
				end
				if_arch x86_64
					mov qword [rsp + 40], 0
					mov [rsp + 64], @t0
				elseif_arch aarch64
					mov x5, 0
					str @t0, [sp]
				end
			end
			addr @t0, iat_NtCreateFile
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_NtCreateFile
			result = sext32(result)
			if result <s 0 then
				movi @t0, 0xc0000034
				if result:32 == t0:32 then
					result = -2
					goto .done
				end
				movi @t0, 0xc0000035
				if result:32 == t0:32 then
					result = -17
					goto .done
				end
				movi @t0, 0xc000003a
				if result:32 == t0:32 then
					result = -2
					goto .done
				end
				movi @t0, 0xc0000022
				if result:32 == t0:32 then
					result = -13
					goto .done
				end
				movi @t0, 0xc0000103
				if result:32 == t0:32 then
					result = -4
					goto .done
				end
				movi @t0, 0xc00000ba
				if result:32 == t0:32 then
					result = -4
					goto .done
				end
				result = -1000
			else
				result = mem64[stack + frame.handle]
			end
			.done:
		end
		ret
	end
native_info:
	do
		let info @ abi.arg2
		frame save abi.lr, locals(data: w32.ByHandleFileInformation), outargs 32, align 16
			addr_stack @info, frame.data
			invoke _handle_info
		end
		ret
	end
_handle_info:
	do
		let out @ abi.arg1, data @ abi.arg2, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, outargs 32, align 16
			let saved @ abi.s0, info @ abi.s1
			saved := out
			info := data
			out := data
			addr @t0, iat_GetFileInformationByHandle
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_GetFileInformationByHandle
			if result == 0 then
				invoke _error
				goto .done
			end
			t0 = mem32[info + w32.ByHandleFileInformation.file_attributes]
			t1 = w32.FILE_ATTRIBUTE_DIRECTORY
			t0 &= t1
			t1 = 1
			if t0 ~= 0 then
				t1 = 2
			end
			mem64[saved + meta.FileMetadata.kind] = t1
			t0 = mem32[info + w32.ByHandleFileInformation.file_size_high]
			t0 <<= 32
			t1 = mem32[info + w32.ByHandleFileInformation.file_size_low]
			t0 |= t1
			mem64[saved + meta.FileMetadata.size] = t0
			t0 = mem32[info + w32.ByHandleFileInformation.vol_serial_num]
			mem64[saved + meta.FileMetadata.device] = t0
			t0 = mem32[info + w32.ByHandleFileInformation.file_index_high]
			t0 <<= 32
			t1 = mem32[info + w32.ByHandleFileInformation.file_index_low]
			t0 |= t1
			mem64[saved + meta.FileMetadata.inode] = t0
			result = 0
			.done:
		end
		ret
	end
// Return the number of UTF-16 units excluding the terminator.
_wide:
	do
		let name @ abi.arg0, dest @ abi.arg1, units @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, outargs 48, align 16
			if_arch x86_64
				mov [rsp + 32], @dest
				mov [rsp + 40], @units
			elseif_arch aarch64
				mov x4, @dest
				mov x5, @units
			end
			units := name
			// Existing native_open modes use the ANSI code page, like CreateFileA.
			if a3 <u 3 then
				name = 0
				dest = 0
			else
				name = w32.CP_UTF8
				dest = w32.MB_ERR_INVALID_CHARS
			end
			a3 = -1
			addr @t0, iat_MultiByteToWideChar
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_MultiByteToWideChar
			if result == 0 then
				invoke _error
			else
				result -= 1
			end
		end
		ret
	end
_open_path:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let parent @ abi.s0, name @ abi.s1, options @ abi.s2, wide @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(short_name: u16[192]), outargs 64, align 16
			parent := a0
			name := a1
			options := a2
			addr_stack @wide, frame.short_name
			a0 := name
			a1 := wide
			a2 = 192
			a3 := options
			invoke _wide
			t0 = -3
			if result == t0 then
				a0 = 0
				movi @a1, _PATH_UNITS * 2
				addr @t0, iat_LocalAlloc
				t0 = mem64[t0]
				invoke_ind @t0 // advise:contract iat_LocalAlloc
				if result == 0 then
					result = -1000
					goto .done
				end
				wide := result
				a0 := name
				a1 := wide
				a2 = _PATH_UNITS
				a3 := options
				invoke _wide
			end
			if result <s 0 then
				goto .release
			elseif result == 0 then
				result = -2
				goto .release
			end
			t0 = -100
			if parent ~= t0 then
				a3 := result
				a0 := parent
				a1 := wide
				a2 := options
				t0 := wide
				t1 = mem16[t0]
				while t1 ~= 0 do
					if t1 == '/' then
						t1 = 92
						mem16[t0] = t1
					end
					t0 += 2
					t1 = mem16[t0]
				end
				invoke _relative_wide
			else
				a0 := wide
				a1 = w32.FILE_READ_ATTRIBUTES
				a2 = 7
				a3 = 0
				movi @t0, w32.FILE_FLAG_BACKUP_SEMANTICS
				if options == 4 then
					movi @t0, w32.FILE_FLAG_BACKUP_SEMANTICS | w32.FILE_FLAG_OPEN_REPARSE_POINT
				end
				if_arch x86_64
					mov qword [rsp + 32], w32.OPEN_EXISTING
					mov [rsp + 40], @t0
					mov qword [rsp + 48], 0
				elseif_arch aarch64
					mov x4, w32.OPEN_EXISTING
					mov x5, @t0
					mov x6, 0
				end
				addr @t0, iat_CreateFileW
				t0 = mem64[t0]
				invoke_ind @t0 // advise:contract iat_CreateFileW
				t0 = -1
				if result == t0 then
					invoke _error
				end
			end
			.release:
			addr_stack @t0, frame.short_name
			if wide ~= t0 then
				name := result
				a0 := wide
				addr @t0, iat_LocalFree
				t0 = mem64[t0]
				invoke_ind @t0 // advise:contract iat_LocalFree
				result := name
			end
			.done:
		end
		ret
	end
// Convert before subtracting the epoch so even pre-1970 fractions stay positive.
_unix_time:
	if_arch x86_64
		mov r8, rdx
		mov rax, rcx
		xor edx, edx
		mov ecx, 10000000
		div rcx
		mov rcx, 11644473600
		sub rax, rcx
		imul rdx, rdx, 100
		mov [r8], rax
		mov [r8 + 8], rdx
		ret
	elseif_arch aarch64
		movi x2, 10000000
		udiv x3, x0, x2
		msub x0, x3, x2, x0
		movi x2, 11644473600
		sub x3, x3, x2
		mov x2, 100
		mul x0, x0, x2
		stp x3, x0, [x1]
		ret
	end
native_fstat:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let handle @ abi.s0, out @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(basic: w32.FileBasicInfo, info: w32.ByHandleFileInformation, tag: w32.FileAttributeTagInfo), outargs 32, align 16
			handle := a0
			out := a1
			addr_stack @a2, frame.info
			invoke _handle_info
			if result ~= 0 then
				goto .done
			end
			a0 := handle
			a1 = w32.FILE_BASIC_INFO
			addr_stack @a2, frame.basic
			a3 = w32.FileBasicInfo.SIZE
			addr @t0, iat_GetFileInformationByHandleEx
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_GetFileInformationByHandleEx
			if result == 0 then
				invoke _error
				goto .done
			end
			t0 = mem32[stack + frame.basic + w32.FileBasicInfo.attributes]
			t0 &= _FILE_ATTRIBUTE_REPARSE_POINT
			if t0 ~= 0 then
				a0 := handle
				a1 = w32.FILE_ATTRIBUTE_TAG_INFO
				addr_stack @a2, frame.tag
				a3 = w32.FileAttributeTagInfo.SIZE
				addr @t0, iat_GetFileInformationByHandleEx
				t0 = mem64[t0]
				invoke_ind @t0 // advise:contract iat_GetFileInformationByHandleEx
				if result == 0 then
					invoke _error
					goto .done
				end
				t0 = mem32[stack + frame.tag + w32.FileAttributeTagInfo.tag]
				movi @t1, w32.IO_REPARSE_TAG_SYMLINK
				if t0 ~= t1 then
					movi @t1, w32.IO_REPARSE_TAG_MOUNT_POINT
				end
				if t0 == t1 then
					t0 = 3
					mem64[out + meta.FileMetadata.kind] = t0
				end
			end
			// Windows supplies no Unix ownership. Synthesize type and rwx from attributes.
			t0 = mem64[out + meta.FileMetadata.kind]
			movi @t1, 0x81b6
			if t0 == 2 then
				movi @t1, 0x41ff
			elseif t0 == 3 then
				movi @t1, 0xa1ff
			end
			t0 = mem32[stack + frame.basic + w32.FileBasicInfo.attributes]
			t0 &= w32.FILE_ATTRIBUTE_READONLY
			if t0 ~= 0 then
				t1 -= 0x92
			end
			mem64[out + meta.FileMetadata.mode] = t1
			t0 = mem32[stack + frame.info + w32.ByHandleFileInformation.num_links]
			mem64[out + meta.FileMetadata.nlink] = t0
			t0 = 0
			mem64[out + meta.FileMetadata.uid] = t0
			mem64[out + meta.FileMetadata.gid] = t0
			a0 = mem64[stack + frame.basic + w32.FileBasicInfo.last_access_time]
			a1 := out
			a1 += meta.FileMetadata.atime
			invoke _unix_time
			a0 = mem64[stack + frame.basic + w32.FileBasicInfo.last_write_time]
			a1 := out
			a1 += meta.FileMetadata.mtime
			invoke _unix_time
			a0 = mem64[stack + frame.basic + w32.FileBasicInfo.change_time]
			a1 := out
			a1 += meta.FileMetadata.ctime
			invoke _unix_time
			result = 0
			.done:
		end
		ret
	end
native_stat_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, handle @ abi.s0, saved @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, outargs 32, align 16
			saved := a3
			a2 += 3
			invoke _open_path
			if result >=s 0 then
				handle := result
				a0 := handle
				a1 := saved
				invoke native_fstat
				saved := result
				a0 := handle
				invoke close
				result := saved
			end
		end
		ret
	end
native_readlink_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let handle @ abi.s0, data @ abi.s1, dest @ abi.s2, capacity @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(received: u32), outargs 64, align 16
			dest := a2
			capacity := a3
			a2 = 4
			invoke _open_path
			if result <s 0 then
				goto .done
			end
			handle := result
			a0 = 0
			a1 = w32.MAXIMUM_REPARSE_DATA_BUFFER_SIZE
			addr @t0, iat_LocalAlloc
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_LocalAlloc
			if result == 0 then
				result = -1000
				goto .close
			end
			data := result
			a0 := handle
			movi @a1, w32.FSCTL_GET_REPARSE_POINT
			a2 = 0
			a3 = 0
			addr_stack @t0, frame.received
			if_arch x86_64
				mov [rsp + 32], @data
				mov qword [rsp + 40], w32.MAXIMUM_REPARSE_DATA_BUFFER_SIZE
				mov [rsp + 48], @t0
				mov qword [rsp + 56], 0
			elseif_arch aarch64
				mov x4, @data
				mov x5, w32.MAXIMUM_REPARSE_DATA_BUFFER_SIZE
				mov x6, @t0
				mov x7, 0
			end
			addr @t0, iat_DeviceIoControl
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_DeviceIoControl
			if result == 0 then
				invoke _error
				goto .release
			end
			// Bound both the declared payload and the selected UTF-16 slice.
			a0 = mem32[stack + frame.received]
			if a0 <u w32.ReparseNames.SIZE then
				goto .invalid
			end
			a1 = mem16[data + w32.ReparseNames.data_length]
			a1 += w32.ReparseNames.substitute_offset
			if a1 >u a0 then
				goto .invalid
			end
			t0 = mem32[data + w32.ReparseNames.tag]
			movi @t1, w32.IO_REPARSE_TAG_SYMLINK
			a2 = w32.ReparseNames.SIZE
			if t0 == t1 then
				a2 += 4
			else
				movi @t1, w32.IO_REPARSE_TAG_MOUNT_POINT
				if t0 ~= t1 then
					goto .invalid
				end
			end
			a3 = mem16[data + w32.ReparseNames.print_length]
			t0 = mem16[data + w32.ReparseNames.print_offset]
			if a3 == 0 then
				a3 = mem16[data + w32.ReparseNames.substitute_length]
				t0 = mem16[data + w32.ReparseNames.substitute_offset]
				if a3 == 0 then
					goto .invalid
				end
			end
			t1 := t0
			t1 |= a3
			t1 &= 1
			if t1 ~= 0 then
				goto .invalid
			end
			a2 += t0
			t1 := a2
			t1 += a3
			if t1 >u a1 then
				goto .invalid
			end
			a2 += data
			a3 >>= 1
			// Reserve one byte without writing a NUL. Clamp before narrowing to int.
			if capacity <=u 1 then
				result = -3
				goto .release
			end
			capacity -= 1
			t0 := a3
			t0 <<= 1
			t0 += a3
			if capacity >u t0 then
				capacity := t0
			end
			a0 = w32.CP_UTF8
			a1 = w32.WC_ERR_INVALID_CHARS
			if_arch x86_64
				mov [rsp + 32], @dest
				mov [rsp + 40], @capacity
				mov qword [rsp + 48], 0
				mov qword [rsp + 56], 0
			elseif_arch aarch64
				mov x4, @dest
				mov x5, @capacity
				mov x6, 0
				mov x7, 0
			end
			addr @t0, iat_WideCharToMultiByte
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_WideCharToMultiByte
			if result == 0 then
				invoke _error
			end
			goto .release
			.invalid:
			result = -4
			.release:
			dest := result
			a0 := data
			addr @t0, iat_LocalFree
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_LocalFree
			result := dest
			.close:
			dest := result
			a0 := handle
			invoke close
			result := dest
			.done:
		end
		ret
	end
native_symlink_at:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let target_path @ abi.s0, parent @ abi.s1, name @ abi.s2, options @ abi.s3, wide @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, outargs 32, align 16
			target_path := a0
			parent := a1
			name := a2
			options := a3
			a0 = 0
			movi @a1, _PATH_UNITS * 4
			addr @t0, iat_LocalAlloc
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_LocalAlloc
			if result == 0 then
				result = -1000
				goto .done
			end
			wide := result
			a0 := target_path
			movi @t0, _PATH_UNITS * 2
			target_path := wide
			target_path += t0
			a1 := target_path
			a2 = _PATH_UNITS
			a3 = 3
			invoke _wide
			if result <s 0 then
				goto .release
			elseif result == 0 then
				result = -4
				goto .release
			end
			// CreateSymbolicLinkW takes a path, not a root handle. Never change process CWD.
			t0 = -100
			if parent ~= t0 then
				a0 := parent
				a1 := wide
				a2 = _PATH_UNITS
				a3 = 0
				addr @t0, iat_GetFinalPathNameByHandleW
				t0 = mem64[t0]
				invoke_ind @t0 // advise:contract iat_GetFinalPathNameByHandleW
				if result == 0 then
					invoke _error
					goto .release
				end
				t0 = _PATH_UNITS
				if result >=u t0 then
					result = -3
					goto .release
				end
				a2 := t0
				a2 -= result
				parent := result
				parent <<= 1
				parent += wide
				parent -= 2
				t0 = mem16[parent]
				parent += 2
				if t0 ~= 92 then
					t0 = 92
					mem16[parent] = t0
					parent += 2
					a2 -= 1
					if a2 == 0 then
						result = -3
						goto .release
					end
				end
			else
				parent := wide
				a2 = _PATH_UNITS
			end
			a0 := name
			a1 := parent
			a3 = 3
			invoke _wide
			if result <s 0 then
				goto .release
			elseif result == 0 then
				result = -2
				goto .release
			end
			t0 = mem16[parent]
			while t0 ~= 0 do
				if t0 == '/' then
					t0 = 92
					mem16[parent] = t0
				end
				parent += 2
				t0 = mem16[parent]
			end
			options |= w32.SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE
			.create:
			a0 := wide
			a1 := target_path
			a2 := options
			addr @t0, iat_CreateSymbolicLinkW
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_CreateSymbolicLinkW
			result &= 255
			if result == 0 then
				invoke _error
				t0 = -4
				if result == t0 then
					if options >=u w32.SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE then
						options -= w32.SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE
						goto .create
					end
				end
			else
				result = 0
			end
			.release:
			name := result
			a0 := wide
			addr @t0, iat_LocalFree
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_LocalFree
			result := name
			.done:
		end
		ret
	end
native_append:
	do
		let a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, result @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(info: u8[56]), outargs 48, align 16
			a1 = 0
			addr_stack @a2, frame.info
			a3 = 56
			if_arch x86_64
				mov qword [rsp + 32], 0
			elseif_arch aarch64
				mov x4, 0
			end
			addr @t0, iat_NtQueryObject
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_NtQueryObject
			result = sext32(result)
			if result <s 0 then
				result = -9
				goto .done
			end
			t0 = mem32[stack + frame.info + 4]
			t1 := t0
			t1 &= 4
			if t1 ~= 0 then
				t0 &= 2
				if t0 == 0 then
					result = 1
					goto .done
				end
			end
			result = 0
			.done:
		end
		ret
	end
native_sync_directory:
	do
		let result @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, outargs 32, align 16
			invoke flush
			if result ~= 0 then
				result = 0
			else
				addr @t0, iat_GetLastError
				t0 = mem64[t0]
				invoke_ind @t0 // advise:contract iat_GetLastError
				if result == w32.ERROR_ACCESS_DENIED then
					result = -95
				elseif result == 1 then
					result = -95
				elseif result == 50 then
					result = -95
				else
					result = -1000
				end
			end
		end
		ret
	end
_error:
	do
		let result @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, outargs 32, align 16
			addr @t0, iat_GetLastError
			t0 = mem64[t0]
			invoke_ind @t0 // advise:contract iat_GetLastError
			t0 = 4390 // ERROR_NOT_A_REPARSE_POINT
			if result == w32.ERROR_FILE_NOT_FOUND then
				result = -2
			elseif result == w32.ERROR_PATH_NOT_FOUND then
				result = -2
			elseif result == w32.ERROR_FILE_EXISTS then
				result = -17
			elseif result == 183 then
				result = -17
			elseif result == w32.ERROR_ACCESS_DENIED then
				result = -13
			elseif result == 1314 then // ERROR_PRIVILEGE_NOT_HELD
				result = -13
			elseif result == w32.ERROR_INVALID_HANDLE then
				result = -9
			elseif result == t0 then
				result = -4
			elseif result == w32.ERROR_INVALID_PARAMETER then
				result = -4
			elseif result == 1113 then // ERROR_NO_UNICODE_TRANSLATION
				result = -4
			elseif result == w32.ERROR_INSUFFICIENT_BUFFER then
				result = -3
			elseif result == 206 then // ERROR_FILENAME_EXCED_RANGE
				result = -3
			elseif result == 50 then
				result = -95
			else
				result = -1000
			end
		end
		ret
	end
end

region text, align=16
	emit native_text

if_arch aarch64

	// open(x0=path, w1=access, w2=creation, w3=flags_attr) -> x0=HANDLE or INVALID_HANDLE_VALUE (-1)
	align 4
	open:
		mov w4, w2
		mov w5, w3
		mov w2, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
		mov x3, 0
		mov x6, 0
		tail [iat_CreateFileA] using x8

		// open_ro(x0=path) -> x0=HANDLE or -1
		align 4
	open_ro:
		movi w1, w32.GENERIC_READ
		mov w2, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
		mov x3, 0
		mov w4, w32.OPEN_EXISTING
		mov w5, w32.FILE_ATTRIBUTE_NORMAL
		mov x6, 0
		tail [iat_CreateFileA] using x8

		// open_rw_create(x0=path) -> x0=HANDLE or -1
		align 4
	open_rw_create:
		movi w1, w32.GENERIC_READ | w32.GENERIC_WRITE
		mov w2, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
		mov x3, 0
		mov w4, w32.OPEN_ALWAYS
		mov w5, w32.FILE_ATTRIBUTE_NORMAL
		mov x6, 0
		tail [iat_CreateFileA] using x8

		// open_write_trunc(x0=path) -> x0=HANDLE or -1
		align 4
	open_write_trunc:
		movi w1, w32.GENERIC_WRITE
		mov w2, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
		mov x3, 0
		mov w4, w32.CREATE_ALWAYS
		mov w5, w32.FILE_ATTRIBUTE_NORMAL
		mov x6, 0
		tail [iat_CreateFileA] using x8

		// close(x0=handle) -> x0=1/0
		align 4
	close:
		frame save x29, x30 align 16
			call [iat_CloseHandle] using x8
			cmp w0, 0
			cset x0, ne
		end
		ret

		// read(x0=handle, x1=dst, x2=len) -> x0=bytes_read >= 0 or -1
		align 4
	read:
		frame save x29, x30, locals(nread: u32) align 16
			str wzr, [sp, frame.nread]
			add x3, sp, frame.nread
			mov x4, 0
			call [iat_ReadFile] using x8
			cbz w0, .fr_err
			ldr w0, [sp, frame.nread]
			b .fr_ret
		.fr_err:
			mov x0, -1
		.fr_ret:
		end
		ret

		// write(x0=handle, x1=src, x2=len) -> x0=bytes_written >= 0 or -1
		align 4
	write:
		frame save x29, x30, locals(nwr: u32) align 16
			str wzr, [sp, frame.nwr]
			add x3, sp, frame.nwr
			mov x4, 0
			call [iat_WriteFile] using x8
			cbz w0, .fw_err
			ldr w0, [sp, frame.nwr]
			b .fw_ret
		.fw_err:
			mov x0, -1
		.fw_ret:
		end
		ret

		// write_all(x0=handle, x1=src, x2=len) -> x0=total_written or -1
		align 4
	write_all:
		frame save x29, x30, x19..x22, locals(nwr: u32) align 16
			mov x19, x0                     // handle
			mov x20, x1                     // cur
			mov x21, x2                     // rem
			mov x22, x2                     // total
		.fwa_lp:
			cbz x21, .fwa_ok
			str wzr, [sp, frame.nwr]
			movi x9, 0x40000000
			cmp x21, x9
			csel x2, x21, x9, lo
			mov x0, x19
			mov x1, x20
			add x3, sp, frame.nwr
			mov x4, 0
			call [iat_WriteFile] using x8
			cbz w0, .fwa_err
			ldr w9, [sp, frame.nwr]
			cbz w9, .fwa_err
			add x20, x20, x9
			sub x21, x21, x9
			b .fwa_lp
		.fwa_ok:
			mov x0, x22
			b .fwa_ret
		.fwa_err:
			mov x0, -1
		.fwa_ret:
		end
		ret

		// seek(x0=handle, x1=offset_i64, w2=move_method) -> x0=new_pos or -1
		align 4
	seek:
		frame save x29, x30, locals(new_pos: u64) align 16
			mov w3, w2
			add x2, sp, frame.new_pos
			str xzr, [x2]
			call [iat_SetFilePointerEx] using x8
			cbz w0, .fsk_err
			ldr x0, [sp, frame.new_pos]
			b .fsk_ret
		.fsk_err:
			mov x0, -1
		.fsk_ret:
		end
		ret

		// flush(x0=handle) -> x0=1/0
		align 4
	flush:
		frame save x29, x30 align 16
			call [iat_FlushFileBuffers] using x8
			cmp w0, 0
			cset x0, ne
		end
		ret

		// ftruncate(x0=handle, x1=size_u64) -> x0=0 or -1
		align 4
	ftruncate:
		frame save x29, x30, x19, x20, locals(cur_pos: u64) align 16
			mov x19, x0                     // handle
			mov x20, x1                     // target size
			str xzr, [sp, frame.cur_pos]
			mov x1, 0
			add x2, sp, frame.cur_pos
			mov w3, w32.FILE_CURRENT
			call [iat_SetFilePointerEx] using x8
			cbz w0, .ft_err

			mov x0, x19
			mov x1, x20
			mov x2, 0
			mov w3, w32.FILE_BEGIN
			call [iat_SetFilePointerEx] using x8
			cbz w0, .ft_err

			mov x0, x19
			call [iat_SetEndOfFile] using x8
			mov x20, x0                     // save SetEndOfFile result

			mov x0, x19
			ldr x1, [sp, frame.cur_pos]
			mov x2, 0
			mov w3, w32.FILE_BEGIN
			call [iat_SetFilePointerEx] using x8

			cbz w20, .ft_err
			mov x0, 0
			b .ft_ret
		.ft_err:
			mov x0, -1
		.ft_ret:
		end
		ret

		// flock(x0=handle, w1=op: LOCK_SH=1, LOCK_EX=2, LOCK_NB=4, LOCK_UN=8) -> x0=0 or -1
		align 4
	flock:
		frame save x29, x30, locals(ov: w32.Overlapped) align 16
			str xzr, [sp, frame.ov + 0]
			str xzr, [sp, frame.ov + 8]
			str xzr, [sp, frame.ov + 16]
			str xzr, [sp, frame.ov + 24]
			cbz w1, .fl_unlock
			tst w1, 8
			b.ne .fl_unlock

			mov w9, 0
			tst w1, 2
			b.eq .fl_chk_nb
			orr w9, w9, _LOCKFILE_EXCLUSIVE_LOCK
		.fl_chk_nb:
			tst w1, 4
			b.eq .fl_do_lock
			orr w9, w9, _LOCKFILE_FAIL_IMMEDIATELY
		.fl_do_lock:
			mov w1, w9
			mov w2, 0
			mov w3, -1
			mov w4, -1
			add x5, sp, frame.ov
			call [iat_LockFileEx] using x8
			b .fl_res
		.fl_unlock:
			mov w1, 0
			mov w2, -1
			mov w3, -1
			add x4, sp, frame.ov
			call [iat_UnlockFileEx] using x8
		.fl_res:
			cbz w0, .fl_err
			mov x0, 0
			b .fl_ret
		.fl_err:
			mov x0, -1
		.fl_ret:
		end
		ret

		// handle_size(x0=handle) -> x0=size_i64 or -1
		align 4
	handle_size:
		frame save x29, x30, locals(sz: u64) align 16
			add x1, sp, frame.sz
			str xzr, [x1]
			call [iat_GetFileSizeEx] using x8
			cbz w0, .fsz_err
			ldr x0, [sp, frame.sz]
			b .fsz_ret
		.fsz_err:
			mov x0, -1
		.fsz_ret:
		end
		ret

		// path_file_size(x0=path) -> x0=size_i64 or -1
		align 4
	path_file_size:
		frame save x29, x30, x19, x20, locals(sz: u64) align 16
			movi w1, w32.GENERIC_READ
			mov w2, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			mov x3, 0
			mov w4, w32.OPEN_EXISTING
			mov w5, w32.FILE_ATTRIBUTE_NORMAL
			mov x6, 0
			call [iat_CreateFileA] using x8
			cmp x0, -1
			b.eq .pfs_err
			mov x19, x0
			add x1, sp, frame.sz
			str xzr, [x1]
			call [iat_GetFileSizeEx] using x8
			cbz w0, .pfs_bad
			ldr x20, [sp, frame.sz]
			b .pfs_close
		.pfs_bad:
			mov x20, -1
		.pfs_close:
			mov x0, x19
			call [iat_CloseHandle] using x8
			mov x0, x20
			b .pfs_ret
		.pfs_err:
			mov x0, -1
		.pfs_ret:
		end
		ret

		// pread(x0=handle, x1=dst, x2=len, x3=offset_u64) -> x0=bytes_read >= 0 or -1
		// Uses OVERLAPPED + manual-reset event + GetOverlappedResult.
		align 4
	pread:
		frame save x29, x30, x19..x23, locals(ov: w32.Overlapped, nread: u32) align 16
			mov x19, x0                     // handle
			mov x20, x1                     // dst
			mov x21, x2                     // len
			mov x22, x3                     // offset

			mov x0, 0
			mov w1, 1
			mov w2, 0
			mov x3, 0
			call [iat_CreateEventA] using x8
			cbz x0, .fpr_noev
			mov x23, x0                     // hEvent

			str xzr, [sp, frame.ov + w32.Overlapped.internal]
			str xzr, [sp, frame.ov + w32.Overlapped.internal_high]
			str w22, [sp, frame.ov + w32.Overlapped.offset]
			lsr x9, x22, 32
			str w9,  [sp, frame.ov + w32.Overlapped.offset_high]
			orr x9, x23, 1                  // low bit suppresses IOCP packet queueing
			str x9,  [sp, frame.ov + w32.Overlapped.h_event]
			str wzr, [sp, frame.nread]

			mov x0, x19
			mov x1, x20
			mov w2, w21
			add x3, sp, frame.nread
			add x4, sp, frame.ov
			call [iat_ReadFile] using x8
			cbnz w0, .fpr_done_ok

			call [iat_GetLastError] using x8
			cmp w0, w32.ERROR_HANDLE_EOF
			b.eq .fpr_eof
			cmp w0, w32.ERROR_IO_PENDING
			b.ne .fpr_fail

			mov x0, x19
			add x1, sp, frame.ov
			add x2, sp, frame.nread
			mov w3, 1                       // bWait = TRUE
			call [iat_GetOverlappedResult] using x8
			cbnz w0, .fpr_done_ok
			call [iat_GetLastError] using x8
			cmp w0, w32.ERROR_HANDLE_EOF
			b.eq .fpr_eof
			b .fpr_fail

		.fpr_eof:
			mov x20, 0
			b .fpr_close
		.fpr_done_ok:
			ldr w20, [sp, frame.nread]
			b .fpr_close
		.fpr_fail:
			mov x20, -1
		.fpr_close:
			mov x0, x23
			call [iat_CloseHandle] using x8
			mov x0, x20
			b .fpr_ret
		.fpr_noev:
			mov x0, -1
		.fpr_ret:
		end
		ret

		// pwrite(x0=handle, x1=src, x2=len, x3=offset_u64) -> x0=bytes_written >= 0 or -1
		align 4
	pwrite:
		frame save x29, x30, x19..x23, locals(ov: w32.Overlapped, nwr: u32) align 16
			mov x19, x0                     // handle
			mov x20, x1                     // src
			mov x21, x2                     // len
			mov x22, x3                     // offset

			mov x0, 0
			mov w1, 1
			mov w2, 0
			mov x3, 0
			call [iat_CreateEventA] using x8
			cbz x0, .fpw_noev
			mov x23, x0

			str xzr, [sp, frame.ov + w32.Overlapped.internal]
			str xzr, [sp, frame.ov + w32.Overlapped.internal_high]
			str w22, [sp, frame.ov + w32.Overlapped.offset]
			lsr x9, x22, 32
			str w9,  [sp, frame.ov + w32.Overlapped.offset_high]
			orr x9, x23, 1                  // low bit suppresses IOCP packet queueing
			str x9,  [sp, frame.ov + w32.Overlapped.h_event]
			str wzr, [sp, frame.nwr]

			mov x0, x19
			mov x1, x20
			mov w2, w21
			add x3, sp, frame.nwr
			add x4, sp, frame.ov
			call [iat_WriteFile] using x8
			cbnz w0, .fpw_done_ok

			call [iat_GetLastError] using x8
			cmp w0, w32.ERROR_IO_PENDING
			b.ne .fpw_fail

			mov x0, x19
			add x1, sp, frame.ov
			add x2, sp, frame.nwr
			mov w3, 1
			call [iat_GetOverlappedResult] using x8
			cbnz w0, .fpw_done_ok
			b .fpw_fail

		.fpw_done_ok:
			ldr w20, [sp, frame.nwr]
			b .fpw_close
		.fpw_fail:
			mov x20, -1
		.fpw_close:
			mov x0, x23
			call [iat_CloseHandle] using x8
			mov x0, x20
			b .fpw_ret
		.fpw_noev:
			mov x0, -1
		.fpw_ret:
		end
		ret

		// exists(x0=path_cstr) -> x0=1/0
		align 4
	exists:
		frame save x29, x30 align 16
			call [iat_GetFileAttributesA] using x8
			cmn w0, 1
			cset x0, ne
		end
		ret

		// is_dir(x0=path_cstr) -> x0=1/0
		align 4
	is_dir:
		frame save x29, x30 align 16
			call [iat_GetFileAttributesA] using x8
			cmn w0, 1
			b.eq .fid_no
			tst w0, w32.FILE_ATTRIBUTE_DIRECTORY
			cset x0, ne
			b .fid_ret
		.fid_no:
			mov x0, 0
		.fid_ret:
		end
		ret

		// delete(x0=path_cstr) -> x0=1/0
		align 4
	delete:
		frame save x29, x30 align 16
			call [iat_DeleteFileA] using x8
			cmp w0, 0
			cset x0, ne
		end
		ret

		// rename(x0=old_cstr, x1=new_cstr) -> x0=1/0
		align 4
	rename:
		frame save x29, x30 align 16
			mov w2, w32.MOVEFILE_REPLACE_EXISTING | w32.MOVEFILE_WRITE_THROUGH
			call [iat_MoveFileExA] using x8
			cmp w0, 0
			cset x0, ne
		end
		ret

		// mkdir(x0=path_cstr, [w1=mode ignored]) -> x0=1/0
		align 4
	mkdir:
		frame save x29, x30 align 16
			mov x1, 0
			call [iat_CreateDirectoryA] using x8
			cmp w0, 0
			cset x0, ne
		end
		ret

		// rmdir(x0=path_cstr) -> x0=1/0
		align 4
	rmdir:
		frame save x29, x30 align 16
			call [iat_RemoveDirectoryA] using x8
			cmp w0, 0
			cset x0, ne
		end
		ret

		// getcwd(x0=buf, x1=cap) -> x0=len > 0 or 0
		align 4
	getcwd:
		mov x2, x0
		mov w0, w1
		mov x1, x2
		tail [iat_GetCurrentDirectoryA] using x8

		// chdir(x0=path_cstr) -> x0=1/0
		align 4
	chdir:
		frame save x29, x30 align 16
			call [iat_SetCurrentDirectoryA] using x8
			cmp w0, 0
			cset x0, ne
		end
		ret

		// get_temp_path(x0=buf, x1=cap) -> x0=len > 0 or 0
		align 4
	get_temp_path:
		mov x2, x0
		mov w0, w1
		mov x1, x2
		tail [iat_GetTempPathA] using x8

		// find_first(x0=pattern_cstr, x1=Win32FindDataA*) -> x0=HANDLE or INVALID_HANDLE_VALUE (-1)
		align 4
	find_first:
		tail [iat_FindFirstFileA] using x8

		// find_next(x0=find_h, x1=Win32FindDataA*) -> x0=1/0
		align 4
	find_next:
		frame save x29, x30 align 16
			call [iat_FindNextFileA] using x8
			cmp w0, 0
			cset x0, ne
		end
		ret

		// find_close(x0=find_h) -> x0=1/0
		align 4
	find_close:
		frame save x29, x30 align 16
			call [iat_FindClose] using x8
			cmp w0, 0
			cset x0, ne
		end
		ret

		// read_file_buf(x0=path, x1=dst, x2=cap) -> x0=total bytes read or -1
		align 4
	read_file_buf:
		frame save x29, x30, x19..x22, locals(nread: u32, probe: u8[8]) align 16
			mov x20, x1                     // dst
			mov x21, x2                     // cap
			movi w1, w32.GENERIC_READ
			mov w2, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			mov x3, 0
			mov w4, w32.OPEN_EXISTING
			mov w5, w32.FILE_ATTRIBUTE_NORMAL
			mov x6, 0
			call [iat_CreateFileA] using x8
			cmp x0, -1
			b.eq .rfb_open_err
			mov x19, x0                     // hFile
			mov x22, 0                      // total
		.rfb_lp:
			cmp x22, x21
			b.hs .rfb_probe
			sub x2, x21, x22
			movi x9, 0x40000000
			cmp x2, x9
			csel x2, x2, x9, lo
			str wzr, [sp, frame.nread]
			mov x0, x19
			add x1, x20, x22
			add x3, sp, frame.nread
			mov x4, 0
			call [iat_ReadFile] using x8
			cbz w0, .rfb_rd_err
			ldr w9, [sp, frame.nread]
			cbz w9, .rfb_close
			add x22, x22, x9
			b .rfb_lp
		.rfb_probe:
			str wzr, [sp, frame.nread]
			mov x0, x19
			add x1, sp, frame.probe
			mov w2, 1
			add x3, sp, frame.nread
			mov x4, 0
			call [iat_ReadFile] using x8
			cbz w0, .rfb_rd_err
			ldr w9, [sp, frame.nread]
			cbz w9, .rfb_close
		.rfb_rd_err:
			mov x22, -1
		.rfb_close:
			mov x0, x19
			call [iat_CloseHandle] using x8
			mov x0, x22
			b .rfb_done
		.rfb_open_err:
			mov x0, -1
		.rfb_done:
		end
		ret

		// write_file_all(x0=path, x1=src, x2=len) -> x0=0 or -1
		align 4
	write_file_all:
		frame save x29, x30, x19..x22, locals(nwr: u32) align 16
			mov x20, x1                     // cur
			mov x21, x2                     // rem
			movi w1, w32.GENERIC_WRITE
			mov w2, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			mov x3, 0
			mov w4, w32.CREATE_ALWAYS
			mov w5, w32.FILE_ATTRIBUTE_NORMAL
			mov x6, 0
			call [iat_CreateFileA] using x8
			cmp x0, -1
			b.eq .wfa_open_err
			mov x19, x0                     // hFile
			mov x22, 0                      // err
		.wfa_lp:
			cbz x21, .wfa_close
			str wzr, [sp, frame.nwr]
			movi x9, 0x40000000
			cmp x21, x9
			csel x2, x21, x9, lo
			mov x0, x19
			mov x1, x20
			add x3, sp, frame.nwr
			mov x4, 0
			call [iat_WriteFile] using x8
			cbz w0, .wfa_err
			ldr w9, [sp, frame.nwr]
			cbz w9, .wfa_err
			add x20, x20, x9
			sub x21, x21, x9
			b .wfa_lp
		.wfa_err:
			mov x22, -1
		.wfa_close:
			mov x0, x19
			call [iat_CloseHandle] using x8
			mov x0, x22
			b .wfa_done
		.wfa_open_err:
			mov x0, -1
		.wfa_done:
		end
		ret

		// mmap_file_ro(x0=path, x1=max_size) -> (x0=addr_or_neg1, x1=size_or_0)
		align 4
	mmap_file_ro:
		frame save x29, x30, x19..x23, locals(sz: u64) align 16
			mov x19, x0                     // path
			mov x20, x1                     // max_sz
			mov x21, -1                     // out_addr
			mov x22, 0                      // out_len

			call [iat_GetFileAttributesA] using x8
			cmn w0, 1
			b.eq .mfr_done
			tst w0, w32.FILE_ATTRIBUTE_DIRECTORY
			b.ne .mfr_done

			mov x0, x19
			movi w1, w32.GENERIC_READ
			mov w2, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			mov x3, 0
			mov w4, w32.OPEN_EXISTING
			mov w5, w32.FILE_ATTRIBUTE_NORMAL
			mov x6, 0
			call [iat_CreateFileA] using x8
			cmp x0, -1
			b.eq .mfr_done
			mov x19, x0                     // hFile

			add x1, sp, frame.sz
			str xzr, [x1]
			call [iat_GetFileSizeEx] using x8
			cbz w0, .mfr_close_f

			ldr x9, [sp, frame.sz]
			cbz x9, .mfr_empty
			cbz x20, .mfr_do_map
			cmp x9, x20
			b.hi .mfr_close_f

		.mfr_do_map:
			mov x22, x9
			mov x0, x19
			mov x1, 0
			mov w2, w32.PAGE_READONLY
			mov w3, 0
			mov w4, 0
			mov x5, 0
			call [iat_CreateFileMappingA] using x8
			cbz x0, .mfr_fail_f
			mov x23, x0                     // hMap

			mov w1, _FILE_MAP_READ
			mov w2, 0
			mov w3, 0
			mov x4, x22
			call [iat_MapViewOfFile] using x8
			mov x21, x0
			mov x0, x23
			call [iat_CloseHandle] using x8
			cbnz x21, .mfr_close_f
		.mfr_fail_f:
			mov x21, -1
			mov x22, 0
			b .mfr_close_f
		.mfr_empty:
			mov x21, 0
			mov x22, 0
		.mfr_close_f:
			mov x0, x19
			call [iat_CloseHandle] using x8
		.mfr_done:
			mov x0, x21
			mov x1, x22
		end
		ret

		// unmap_file_ro(x0=addr, x1=len_ignored) -> x0=0 or -1
		align 4
	unmap_file_ro:
		cbz x0, .um_ok
		frame save x29, x30 align 16
			call [iat_UnmapViewOfFile] using x8
			cbz w0, .um_err
			mov x0, 0
			b .um_ret
		.um_err:
			mov x0, -1
		.um_ret:
		end
		ret
	.um_ok:
		mov x0, 0
		ret

		// dir_walk_close(x0=w)
		align 4
	dir_walk_close:
		cbz x0, .dwc_ret
		frame save x29, x30, x19..x21 align 16
			mov x19, x0                     // w
			ldr w20, [x19, DirWalker.depth]
			ldr x21, [x19, DirWalker.frames_ptr]
			cbz x21, .dwc_zero
		.dwc_lp:
			cbz w20, .dwc_zero
			sub w20, w20, 1
			add x9, x21, x20, lsl 4         // frames_ptr + idx * 16
			ldr x0, [x9, _Win32WalkFrame.find_h]
			cbz x0, .dwc_lp
			cmp x0, -1
			b.eq .dwc_lp
			call [iat_FindClose] using x8
			b .dwc_lp
		.dwc_zero:
			str wzr, [x19, DirWalker.depth]
			str wzr, [x19, DirWalker.dent_pos]
			str wzr, [x19, DirWalker.dent_len]
		end
	.dwc_ret:
		ret

		// dir_walk_init(x0=w, x1=root_path, x2=scratch, x3=scratch_cap, x4=max_depth) -> x0=0 or -1
		align 4
	dir_walk_init:
		frame save x29, x30, x19..x24, locals(root_len: u64, max_depth: u64, path_cap: u64) align 16
			mov x19, x0                     // w
			mov x20, x1                     // root
			mov x22, x2                     // scratch
			mov x23, x3                     // scratch_cap
			str x4, [sp, frame.max_depth]

			cbz x19, .dwi_err
			str xzr, [x19, DirWalker.frames_ptr]
			str wzr, [x19, DirWalker.depth]
			str wzr, [x19, DirWalker.dent_pos]
			str wzr, [x19, DirWalker.dent_len]

			cbz x20, .dwi_err
			cbz x22, .dwi_err
			cbz x4, .dwi_err

			// Verify root_path is an existing directory
			mov x0, x20
			call [iat_GetFileAttributesA] using x8
			cmn w0, 1
			b.eq .dwi_err
			tst w0, w32.FILE_ATTRIBUTE_DIRECTORY
			b.eq .dwi_err

			// Compute root_len and strip trailing '/' or '\' (keeping length >= 1)
			mov x9, 0
		.dwi_len_lp:
			ldrb w10, [x20, x9]
			cbz w10, .dwi_len_done
			add x9, x9, 1
			b .dwi_len_lp
		.dwi_len_done:
			cbz x9, .dwi_err
		.dwi_trim_lp:
			cmp x9, 1
			b.ls .dwi_trim_done
			sub x10, x9, 1
			ldrb w11, [x20, x10]
			cmp w11, '/'
			b.eq .dwi_trim_do
			cmp w11, '\\'
			b.ne .dwi_trim_done
		.dwi_trim_do:
			mov x9, x10
			b .dwi_trim_lp
		.dwi_trim_done:
			str x9, [sp, frame.root_len]

			// Align frames_p to 8 bytes
			add x21, x22, 7
			and x21, x21, -8                // frames_p
			sub x10, x21, x22               // pad
			cmp x10, x23
			b.hs .dwi_err
			ldr x4, [sp, frame.max_depth]
			movi x11, 0x08000000
			cmp x4, x11
			b.hi .dwi_err

			sub x11, x23, x10               // rem after pad
			lsl x12, x4, 4                  // max_depth * 16
			cmp x12, x11
			b.hs .dwi_err
			sub x11, x11, x12               // rem after frames
			add x22, x21, x12               // dent_p (Win32FindDataA, 320 bytes)
			mov x12, w32.Win32FindDataA.SIZE
			cmp x11, x12
			b.ls .dwi_err
			sub x11, x11, x12               // path_cap
			add x24, x22, x12               // path_p
			add x12, x9, 4                  // need root_len + "/*" + NUL + slack
			cmp x11, x12
			b.lo .dwi_err
			str x11, [sp, frame.path_cap]

			// Copy root_path into path_p
			mov x10, 0
		.dwi_cp:
			cmp x10, x9
			b.hs .dwi_cp_done
			ldrb w11, [x20, x10]
			strb w11, [x24, x10]
			add x10, x10, 1
			b .dwi_cp
		.dwi_cp_done:
			strb wzr, [x24, x9]

			// Initialize frame 0 (unopened) and walker
			str xzr, [x21, _Win32WalkFrame.find_h]
			str w9, [x21, _Win32WalkFrame.path_len]
			str wzr, [x21, _Win32WalkFrame._pad]
			str x21, [x19, DirWalker.frames_ptr]
			str x22, [x19, DirWalker.dent_buf]
			str x24, [x19, DirWalker.path_buf]
			mov w9, w32.Win32FindDataA.SIZE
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
		.dwi_err:
			mov x0, -1
		.dwi_done:
		end
		ret

		// dir_walk_next(x0=w, x1=out) -> x0=1 (entry), 0 (done), or -1 (error)
		align 4
	dir_walk_next:
		frame save x29, x30, x19..x24, locals(cur_depth: u64) align 16
			mov x19, x0                     // w
			mov x20, x1                     // out
			cbz x19, .dwn_err
			cbz x20, .dwn_err

		.dwn_loop:
			ldr w9, [x19, DirWalker.depth]
			cbz w9, .dwn_eof
			str x9, [sp, frame.cur_depth]
			sub x10, x9, 1
			ldr x11, [x19, DirWalker.frames_ptr]
			add x21, x11, x10, lsl 4        // cur_frame
			ldr x22, [x21, _Win32WalkFrame.find_h]
			ldr w23, [x21, _Win32WalkFrame.path_len]
			ldr x24, [x19, DirWalker.dent_buf]

			cbnz x22, .dwn_next

			// Open directory with "<prefix>/*"
			ldr x9, [x19, DirWalker.path_buf]
			ldr w10, [x19, DirWalker.path_cap]
			add x11, x23, 3
			cmp x11, x10
			b.hi .dwn_close_err
			mov w11, '/'
			strb w11, [x9, x23]
			add x12, x23, 1
			mov w11, '*'
			strb w11, [x9, x12]
			add x12, x23, 2
			strb wzr, [x9, x12]

			mov x0, x9
			mov x1, x24
			call [iat_FindFirstFileA] using x8
			ldr x9, [x19, DirWalker.path_buf]
			strb wzr, [x9, x23]
			cmp x0, -1
			b.eq .dwn_pop_only
			str x0, [x21, _Win32WalkFrame.find_h]
			b .dwn_got_entry

		.dwn_next:
			mov x0, x22
			mov x1, x24
			call [iat_FindNextFileA] using x8
			cbnz w0, .dwn_got_entry
			mov x0, x22
			call [iat_FindClose] using x8
		.dwn_pop_only:
			ldr x9, [sp, frame.cur_depth]
			sub x9, x9, 1
			str w9, [x19, DirWalker.depth]
			b .dwn_loop

		.dwn_got_entry:
			add x14, x24, w32.Win32FindDataA.file_name
			// Skip "." and ".."
			ldrb w12, [x14]
			cmp w12, '.'
			b.ne .dwn_nm_len
			ldrb w12, [x14, 1]
			cbz w12, .dwn_loop
			cmp w12, '.'
			b.ne .dwn_nm_len
			ldrb w12, [x14, 2]
			cbz w12, .dwn_loop

		.dwn_nm_len:
			mov x12, 0
		.dwn_nl_lp:
			ldrb w13, [x14, x12]
			cbz w13, .dwn_nl_done
			add x12, x12, 1
			b .dwn_nl_lp
		.dwn_nl_done:
			ldr x9, [x19, DirWalker.path_buf]
			ldr w10, [x19, DirWalker.path_cap]
			add x13, x23, 1
			add x13, x13, x12               // full_len = prefix_len + 1 + name_len
			add x15, x13, 1
			cmp x15, x10
			b.hi .dwn_close_err

			mov w15, '/'
			strb w15, [x9, x23]
			add x10, x23, 1
			mov x11, 0
		.dwn_cp:
			cmp x11, x12
			b.hs .dwn_cp_done
			ldrb w15, [x14, x11]
			strb w15, [x9, x10]
			add x11, x11, 1
			add x10, x10, 1
			b .dwn_cp
		.dwn_cp_done:
			strb wzr, [x9, x10]

			// Classify d_type from file_attributes
			ldr w10, [x24, w32.Win32FindDataA.file_attributes]
			tst w10, _FILE_ATTRIBUTE_REPARSE_POINT
			b.ne .dwn_is_lnk
			tst w10, w32.FILE_ATTRIBUTE_DIRECTORY
			b.ne .dwn_is_dir
			mov w10, _DT_REG
			b .dwn_fill
		.dwn_is_lnk:
			mov w10, _DT_LNK
			b .dwn_fill
		.dwn_is_dir:
			mov w10, _DT_DIR
		.dwn_fill:
			str x9, [x20, DirWalkEntry.path_ptr]
			str w13, [x20, DirWalkEntry.path_len]
			strb w10, [x20, DirWalkEntry.d_type]
			ldr x11, [sp, frame.cur_depth]
			sub x12, x11, 1
			strb w12, [x20, DirWalkEntry.depth]
			strh wzr, [x20, DirWalkEntry._pad]
			str xzr, [x20, DirWalkEntry.d_ino]

			// Push child frame if d_type == _DT_DIR && cur_depth < max_depth
			cmp w10, _DT_DIR
			b.ne .dwn_ret1
			ldr w12, [x19, DirWalker.max_depth]
			cmp x11, x12
			b.hs .dwn_ret1
			ldr x14, [x19, DirWalker.frames_ptr]
			add x14, x14, x11, lsl 4
			str xzr, [x14, _Win32WalkFrame.find_h]
			str w13, [x14, _Win32WalkFrame.path_len]
			str wzr, [x14, _Win32WalkFrame._pad]
			add x11, x11, 1
			str w11, [x19, DirWalker.depth]

		.dwn_ret1:
			mov x0, 1
			b .dwn_done
		.dwn_eof:
			mov x0, 0
			b .dwn_done
		.dwn_close_err:
			mov x0, x19
			bl dir_walk_close
		.dwn_err:
			mov x0, -1
		.dwn_done:
		end
		ret

	elseif_arch x86_64

		// open(rcx=path, edx=access, r8d=creation, r9d=flags_attr) -> rax=HANDLE or -1
		align 16
	open:
		frame outargs 64 align 16
			mov [rsp + 32], r8d             // dwCreationDisposition
			mov [rsp + 40], r9d             // dwFlagsAndAttributes
			mov qword [rsp + 48], 0         // hTemplateFile = NULL
			mov r8d, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			xor r9d, r9d                    // lpSecurityAttributes = NULL
			call [iat_CreateFileA] // advise:contract iat_CreateFileA
		end
		ret

		// open_ro(rcx=path) -> rax=HANDLE or -1
		align 16
	open_ro:
		frame outargs 64 align 16
			mov edx, w32.GENERIC_READ
			mov r8d, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			xor r9d, r9d
			mov dword [rsp + 32], w32.OPEN_EXISTING
			mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
			mov qword [rsp + 48], 0
			call [iat_CreateFileA] // advise:contract iat_CreateFileA
		end
		ret

		// open_rw_create(rcx=path) -> rax=HANDLE or -1
		align 16
	open_rw_create:
		frame outargs 64 align 16
			mov edx, w32.GENERIC_READ | w32.GENERIC_WRITE
			mov r8d, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			xor r9d, r9d
			mov dword [rsp + 32], w32.OPEN_ALWAYS
			mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
			mov qword [rsp + 48], 0
			call [iat_CreateFileA] // advise:contract iat_CreateFileA
		end
		ret

		// open_write_trunc(rcx=path) -> rax=HANDLE or -1
		align 16
	open_write_trunc:
		frame outargs 64 align 16
			mov edx, w32.GENERIC_WRITE
			mov r8d, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			xor r9d, r9d
			mov dword [rsp + 32], w32.CREATE_ALWAYS
			mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
			mov qword [rsp + 48], 0
			call [iat_CreateFileA] // advise:contract iat_CreateFileA
		end
		ret

		// close(rcx=handle) -> rax=1/0
		align 16
	close:
		frame outargs 32 align 16
			call [iat_CloseHandle] // advise:contract iat_CloseHandle
			test eax, eax
			setnz al
			movzx eax, al
		end
		ret

		// read(rcx=handle, rdx=dst, r8=len) -> rax=bytes_read >= 0 or -1
		align 16
	read:
		frame outargs 48, locals(nread: u32) align 16
			mov dword [rsp + frame.nread], 0
			lea r9, [rsp + frame.nread]
			mov qword [rsp + 32], 0
			call [iat_ReadFile] // advise:contract iat_ReadFile
			test eax, eax
			jz .fr_err
			mov eax, [rsp + frame.nread]
			jmp .fr_ret
		.fr_err:
			mov rax, -1
		.fr_ret:
		end
		ret

		// write(rcx=handle, rdx=src, r8=len) -> rax=bytes_written >= 0 or -1
		align 16
	write:
		frame outargs 48, locals(nwr: u32) align 16
			mov dword [rsp + frame.nwr], 0
			lea r9, [rsp + frame.nwr]
			mov qword [rsp + 32], 0
			call [iat_WriteFile] // advise:contract iat_WriteFile
			test eax, eax
			jz .fw_err
			mov eax, [rsp + frame.nwr]
			jmp .fw_ret
		.fw_err:
			mov rax, -1
		.fw_ret:
		end
		ret

		// write_all(rcx=handle, rdx=src, r8=len) -> rax=total_written or -1
		align 16
	write_all:
		frame save rbx, r12, r13, r14, outargs 48, locals(nwr: u32) align 16
			mov rbx, rcx
			mov r12, rdx
			mov r13, r8
			mov r14, r8
		.fwa_lp:
			test r13, r13
			jz .fwa_ok
			mov dword [rsp + frame.nwr], 0
			mov r8d, 0x40000000
			cmp r13, r8
			cmovb r8, r13
			mov rcx, rbx
			mov rdx, r12
			lea r9, [rsp + frame.nwr]
			mov qword [rsp + 32], 0
			call [iat_WriteFile] // advise:contract iat_WriteFile
			test eax, eax
			jz .fwa_err
			mov eax, [rsp + frame.nwr]
			test eax, eax
			jz .fwa_err
			add r12, rax
			sub r13, rax
			jmp .fwa_lp
		.fwa_ok:
			mov rax, r14
			jmp .fwa_ret
		.fwa_err:
			mov rax, -1
		.fwa_ret:
		end
		ret

		// seek(rcx=handle, rdx=offset_i64, r8d=move_method) -> rax=new_pos or -1
		align 16
	seek:
		frame outargs 32, locals(new_pos: u64) align 16
			mov qword [rsp + frame.new_pos], 0
			mov r9d, r8d
			lea r8, [rsp + frame.new_pos]
			call [iat_SetFilePointerEx] // advise:contract iat_SetFilePointerEx
			test eax, eax
			jz .fsk_err
			mov rax, [rsp + frame.new_pos]
			jmp .fsk_ret
		.fsk_err:
			mov rax, -1
		.fsk_ret:
		end
		ret

		// flush(rcx=handle) -> rax=1/0
		align 16
	flush:
		frame outargs 32 align 16
			call [iat_FlushFileBuffers] // advise:contract iat_FlushFileBuffers
			test eax, eax
			setnz al
			movzx eax, al
		end
		ret

		// ftruncate(rcx=handle, rdx=size_u64) -> rax=0 or -1
		align 16
	ftruncate:
		frame save rbx, r12, outargs 32, locals(cur_pos: u64) align 16
			mov rbx, rcx                    // handle
			mov r12, rdx                    // size
			mov qword [rsp + frame.cur_pos], 0
			xor edx, edx
			lea r8, [rsp + frame.cur_pos]
			mov r9d, w32.FILE_CURRENT
			call [iat_SetFilePointerEx] // advise:contract iat_SetFilePointerEx
			test eax, eax
			jz .ft_err

			mov rcx, rbx
			mov rdx, r12
			xor r8d, r8d
			mov r9d, w32.FILE_BEGIN
			call [iat_SetFilePointerEx] // advise:contract iat_SetFilePointerEx
			test eax, eax
			jz .ft_err

			mov rcx, rbx
			call [iat_SetEndOfFile] // advise:contract iat_SetEndOfFile
			mov r12, rax

			mov rcx, rbx
			mov rdx, [rsp + frame.cur_pos]
			xor r8d, r8d
			mov r9d, w32.FILE_BEGIN
			call [iat_SetFilePointerEx] // advise:contract iat_SetFilePointerEx

			test r12d, r12d
			jz .ft_err
			xor eax, eax
			jmp .ft_ret
		.ft_err:
			mov rax, -1
		.ft_ret:
		end
		ret

		// flock(rcx=handle, edx=op: LOCK_SH=1, LOCK_EX=2, LOCK_NB=4, LOCK_UN=8) -> rax=0 or -1
		align 16
	flock:
		frame outargs 48, locals(ov: w32.Overlapped) align 16
			mov qword [rsp + frame.ov + 0], 0
			mov qword [rsp + frame.ov + 8], 0
			mov qword [rsp + frame.ov + 16], 0
			mov qword [rsp + frame.ov + 24], 0
			test edx, edx
			jz .fl_unlock
			test edx, 8
			jnz .fl_unlock

			xor r10d, r10d
			test edx, 2
			jz .fl_chk_nb
			or r10d, _LOCKFILE_EXCLUSIVE_LOCK
		.fl_chk_nb:
			test edx, 4
			jz .fl_do_lock
			or r10d, _LOCKFILE_FAIL_IMMEDIATELY
		.fl_do_lock:
			mov edx, r10d
			xor r8d, r8d
			mov r9d, -1
			mov dword [rsp + 32], -1
			lea rax, [rsp + frame.ov]
			mov [rsp + 40], rax
			call [iat_LockFileEx] // advise:contract iat_LockFileEx
			jmp .fl_res
		.fl_unlock:
			xor edx, edx
			mov r8d, -1
			mov r9d, -1
			lea rax, [rsp + frame.ov]
			mov [rsp + 32], rax
			call [iat_UnlockFileEx] // advise:contract iat_UnlockFileEx
		.fl_res:
			test eax, eax
			jz .fl_err
			xor eax, eax
			jmp .fl_ret
		.fl_err:
			mov rax, -1
		.fl_ret:
		end
		ret

		// handle_size(rcx=handle) -> rax=size_i64 or -1
		align 16
	handle_size:
		frame outargs 32, locals(sz: u64) align 16
			mov qword [rsp + frame.sz], 0
			lea rdx, [rsp + frame.sz]
			call [iat_GetFileSizeEx] // advise:contract iat_GetFileSizeEx
			test eax, eax
			jz .fsz_err
			mov rax, [rsp + frame.sz]
			jmp .fsz_ret
		.fsz_err:
			mov rax, -1
		.fsz_ret:
		end
		ret

		// path_file_size(rcx=path) -> rax=size_i64 or -1
		align 16
	path_file_size:
		frame save rbx, r12, outargs 64, locals(sz: u64) align 16
			mov edx, w32.GENERIC_READ
			mov r8d, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			xor r9d, r9d
			mov dword [rsp + 32], w32.OPEN_EXISTING
			mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
			mov qword [rsp + 48], 0
			call [iat_CreateFileA] // advise:contract iat_CreateFileA
			cmp rax, -1
			je .pfs_err
			mov rbx, rax
			mov qword [rsp + frame.sz], 0
			mov rcx, rbx
			lea rdx, [rsp + frame.sz]
			call [iat_GetFileSizeEx] // advise:contract iat_GetFileSizeEx
			test eax, eax
			jz .pfs_bad
			mov r12, [rsp + frame.sz]
			jmp .pfs_close
		.pfs_bad:
			mov r12, -1
		.pfs_close:
			mov rcx, rbx
			call [iat_CloseHandle] // advise:contract iat_CloseHandle
			mov rax, r12
			jmp .pfs_ret
		.pfs_err:
			mov rax, -1
		.pfs_ret:
		end
		ret

		// pread(rcx=handle, rdx=dst, r8=len, r9=offset_u64) -> rax=bytes_read >= 0 or -1
		align 16
	pread:
		frame save rbx, rdi, rsi, r12, r13, outargs 48, locals(ov: w32.Overlapped, nread: u32) align 16
			mov rbx, rcx                    // handle
			mov rdi, rdx                    // dst
			mov rsi, r8                     // len
			mov r12, r9                     // offset

			xor ecx, ecx
			mov edx, 1                      // manual-reset
			xor r8d, r8d
			xor r9d, r9d
			call [iat_CreateEventA] // advise:contract iat_CreateEventA
			test rax, rax
			jz .fpr_noev
			mov r13, rax                    // hEvent

			mov qword [rsp + frame.ov + w32.Overlapped.internal], 0
			mov qword [rsp + frame.ov + w32.Overlapped.internal_high], 0
			mov [rsp + frame.ov + w32.Overlapped.offset], r12d
			mov rax, r12
			shr rax, 32
			mov [rsp + frame.ov + w32.Overlapped.offset_high], eax
			mov rax, r13
			or rax, 1                       // low bit suppresses IOCP packet queueing
			mov [rsp + frame.ov + w32.Overlapped.h_event], rax
			mov dword [rsp + frame.nread], 0

			mov rcx, rbx
			mov rdx, rdi
			mov r8d, esi
			lea r9, [rsp + frame.nread]
			lea rax, [rsp + frame.ov]
			mov [rsp + 32], rax
			call [iat_ReadFile] // advise:contract iat_ReadFile
			test eax, eax
			jnz .fpr_done_ok

			call [iat_GetLastError] // advise:contract iat_GetLastError
			cmp eax, w32.ERROR_HANDLE_EOF
			je .fpr_eof
			cmp eax, w32.ERROR_IO_PENDING
			jne .fpr_fail

			mov rcx, rbx
			lea rdx, [rsp + frame.ov]
			lea r8, [rsp + frame.nread]
			mov r9d, 1
			call [iat_GetOverlappedResult] // advise:contract iat_GetOverlappedResult
			test eax, eax
			jnz .fpr_done_ok
			call [iat_GetLastError] // advise:contract iat_GetLastError
			cmp eax, w32.ERROR_HANDLE_EOF
			je .fpr_eof
			jmp .fpr_fail

		.fpr_eof:
			xor edi, edi
			jmp .fpr_close
		.fpr_done_ok:
			mov edi, [rsp + frame.nread]
			jmp .fpr_close
		.fpr_fail:
			mov rdi, -1
		.fpr_close:
			mov rcx, r13
			call [iat_CloseHandle] // advise:contract iat_CloseHandle
			mov rax, rdi
			jmp .fpr_ret
		.fpr_noev:
			mov rax, -1
		.fpr_ret:
		end
		ret

		// pwrite(rcx=handle, rdx=src, r8=len, r9=offset_u64) -> rax=bytes_written >= 0 or -1
		align 16
	pwrite:
		frame save rbx, rdi, rsi, r12, r13, outargs 48, locals(ov: w32.Overlapped, nwr: u32) align 16
			mov rbx, rcx
			mov rdi, rdx
			mov rsi, r8
			mov r12, r9

			xor ecx, ecx
			mov edx, 1
			xor r8d, r8d
			xor r9d, r9d
			call [iat_CreateEventA] // advise:contract iat_CreateEventA
			test rax, rax
			jz .fpw_noev
			mov r13, rax

			mov qword [rsp + frame.ov + w32.Overlapped.internal], 0
			mov qword [rsp + frame.ov + w32.Overlapped.internal_high], 0
			mov [rsp + frame.ov + w32.Overlapped.offset], r12d
			mov rax, r12
			shr rax, 32
			mov [rsp + frame.ov + w32.Overlapped.offset_high], eax
			mov rax, r13
			or rax, 1                       // low bit suppresses IOCP packet queueing
			mov [rsp + frame.ov + w32.Overlapped.h_event], rax
			mov dword [rsp + frame.nwr], 0

			mov rcx, rbx
			mov rdx, rdi
			mov r8d, esi
			lea r9, [rsp + frame.nwr]
			lea rax, [rsp + frame.ov]
			mov [rsp + 32], rax
			call [iat_WriteFile] // advise:contract iat_WriteFile
			test eax, eax
			jnz .fpw_done_ok

			call [iat_GetLastError] // advise:contract iat_GetLastError
			cmp eax, w32.ERROR_IO_PENDING
			jne .fpw_fail

			mov rcx, rbx
			lea rdx, [rsp + frame.ov]
			lea r8, [rsp + frame.nwr]
			mov r9d, 1
			call [iat_GetOverlappedResult] // advise:contract iat_GetOverlappedResult
			test eax, eax
			jnz .fpw_done_ok
			jmp .fpw_fail

		.fpw_done_ok:
			mov edi, [rsp + frame.nwr]
			jmp .fpw_close
		.fpw_fail:
			mov rdi, -1
		.fpw_close:
			mov rcx, r13
			call [iat_CloseHandle] // advise:contract iat_CloseHandle
			mov rax, rdi
			jmp .fpw_ret
		.fpw_noev:
			mov rax, -1
		.fpw_ret:
		end
		ret

		// exists(rcx=path_cstr) -> rax=1/0
		align 16
	exists:
		frame outargs 32 align 16
			call [iat_GetFileAttributesA] // advise:contract iat_GetFileAttributesA
			cmp eax, -1
			setne al
			movzx eax, al
		end
		ret

		// is_dir(rcx=path_cstr) -> rax=1/0
		align 16
	is_dir:
		frame outargs 32 align 16
			call [iat_GetFileAttributesA] // advise:contract iat_GetFileAttributesA
			cmp eax, -1
			je .fid_no
			test eax, w32.FILE_ATTRIBUTE_DIRECTORY
			setnz al
			movzx eax, al
			jmp .fid_ret
		.fid_no:
			xor eax, eax
		.fid_ret:
		end
		ret

		// delete(rcx=path_cstr) -> rax=1/0
		align 16
	delete:
		frame outargs 32 align 16
			call [iat_DeleteFileA] // advise:contract iat_DeleteFileA
			test eax, eax
			setnz al
			movzx eax, al
		end
		ret

		// rename(rcx=old_cstr, rdx=new_cstr) -> rax=1/0
		align 16
	rename:
		frame outargs 32 align 16
			mov r8d, w32.MOVEFILE_REPLACE_EXISTING | w32.MOVEFILE_WRITE_THROUGH
			call [iat_MoveFileExA] // advise:contract iat_MoveFileExA
			test eax, eax
			setnz al
			movzx eax, al
		end
		ret

		// mkdir(rcx=path_cstr, [edx=mode ignored]) -> rax=1/0
		align 16
	mkdir:
		frame outargs 32 align 16
			xor edx, edx
			call [iat_CreateDirectoryA] // advise:contract iat_CreateDirectoryA
			test eax, eax
			setnz al
			movzx eax, al
		end
		ret

		// rmdir(rcx=path_cstr) -> rax=1/0
		align 16
	rmdir:
		frame outargs 32 align 16
			call [iat_RemoveDirectoryA] // advise:contract iat_RemoveDirectoryA
			test eax, eax
			setnz al
			movzx eax, al
		end
		ret

		// getcwd(rcx=buf, rdx=cap) -> rax=len > 0 or 0
		align 16
	getcwd:
		frame outargs 32 align 16
			mov r8, rcx
			mov ecx, edx
			mov rdx, r8
			call [iat_GetCurrentDirectoryA] // advise:contract iat_GetCurrentDirectoryA
		end
		ret

		// chdir(rcx=path_cstr) -> rax=1/0
		align 16
	chdir:
		frame outargs 32 align 16
			call [iat_SetCurrentDirectoryA] // advise:contract iat_SetCurrentDirectoryA
			test eax, eax
			setnz al
			movzx eax, al
		end
		ret

		// get_temp_path(rcx=buf, rdx=cap) -> rax=len > 0 or 0
		align 16
	get_temp_path:
		frame outargs 32 align 16
			mov r8, rcx
			mov ecx, edx
			mov rdx, r8
			call [iat_GetTempPathA] // advise:contract iat_GetTempPathA
		end
		ret

		// find_first(rcx=pattern_cstr, rdx=Win32FindDataA*) -> rax=HANDLE or -1
		align 16
	find_first:
		frame outargs 32 align 16
			call [iat_FindFirstFileA] // advise:contract iat_FindFirstFileA
		end
		ret

		// find_next(rcx=find_h, rdx=Win32FindDataA*) -> rax=1/0
		align 16
	find_next:
		frame outargs 32 align 16
			call [iat_FindNextFileA] // advise:contract iat_FindNextFileA
			test eax, eax
			setnz al
			movzx eax, al
		end
		ret

		// find_close(rcx=find_h) -> rax=1/0
		align 16
	find_close:
		frame outargs 32 align 16
			call [iat_FindClose] // advise:contract iat_FindClose
			test eax, eax
			setnz al
			movzx eax, al
		end
		ret

		// read_file_buf(rcx=path, rdx=dst, r8=cap) -> rax=total bytes read or -1
		align 16
	read_file_buf:
		frame save rbx, r12, r13, r14, outargs 64, locals(nread: u32, probe: u8[8]) align 16
			mov r12, rdx                    // dst
			mov r13, r8                     // cap
			mov edx, w32.GENERIC_READ
			mov r8d, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			xor r9d, r9d
			mov dword [rsp + 32], w32.OPEN_EXISTING
			mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
			mov qword [rsp + 48], 0
			call [iat_CreateFileA] // advise:contract iat_CreateFileA
			cmp rax, -1
			je .rfb_open_err
			mov rbx, rax                    // hFile
			xor r14d, r14d                  // total
		.rfb_lp:
			cmp r14, r13
			jae .rfb_probe
			mov r8, r13
			sub r8, r14
			mov eax, 0x40000000
			cmp r8, rax
			cmova r8, rax
			mov dword [rsp + frame.nread], 0
			mov rcx, rbx
			lea rdx, [r12 + r14]
			lea r9, [rsp + frame.nread]
			mov qword [rsp + 32], 0
			call [iat_ReadFile] // advise:contract iat_ReadFile
			test eax, eax
			jz .rfb_rd_err
			mov eax, [rsp + frame.nread]
			test eax, eax
			jz .rfb_close
			add r14, rax
			jmp .rfb_lp
		.rfb_probe:
			mov dword [rsp + frame.nread], 0
			mov rcx, rbx
			lea rdx, [rsp + frame.probe]
			mov r8d, 1
			lea r9, [rsp + frame.nread]
			mov qword [rsp + 32], 0
			call [iat_ReadFile] // advise:contract iat_ReadFile
			test eax, eax
			jz .rfb_rd_err
			mov eax, [rsp + frame.nread]
			test eax, eax
			jz .rfb_close
		.rfb_rd_err:
			mov r14, -1
		.rfb_close:
			mov rcx, rbx
			call [iat_CloseHandle] // advise:contract iat_CloseHandle
			mov rax, r14
			jmp .rfb_done
		.rfb_open_err:
			mov rax, -1
		.rfb_done:
		end
		ret

		// write_file_all(rcx=path, rdx=src, r8=len) -> rax=0 or -1
		align 16
	write_file_all:
		frame save rbx, r12, r13, r14, outargs 64, locals(nwr: u32) align 16
			mov r12, rdx                    // cur
			mov r13, r8                     // rem
			mov edx, w32.GENERIC_WRITE
			mov r8d, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			xor r9d, r9d
			mov dword [rsp + 32], w32.CREATE_ALWAYS
			mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
			mov qword [rsp + 48], 0
			call [iat_CreateFileA] // advise:contract iat_CreateFileA
			cmp rax, -1
			je .wfa_open_err
			mov rbx, rax                    // hFile
			xor r14d, r14d                  // err
		.wfa_lp:
			test r13, r13
			jz .wfa_close
			mov dword [rsp + frame.nwr], 0
			mov r8d, 0x40000000
			cmp r13, r8
			cmovb r8, r13
			mov rcx, rbx
			mov rdx, r12
			lea r9, [rsp + frame.nwr]
			mov qword [rsp + 32], 0
			call [iat_WriteFile] // advise:contract iat_WriteFile
			test eax, eax
			jz .wfa_err
			mov eax, [rsp + frame.nwr]
			test eax, eax
			jz .wfa_err
			add r12, rax
			sub r13, rax
			jmp .wfa_lp
		.wfa_err:
			mov r14, -1
		.wfa_close:
			mov rcx, rbx
			call [iat_CloseHandle] // advise:contract iat_CloseHandle
			mov rax, r14
			jmp .wfa_done
		.wfa_open_err:
			mov rax, -1
		.wfa_done:
		end
		ret

		// mmap_file_ro(rcx=path, rdx=max_size) -> (rax=addr_or_neg1, rdx=size_or_0)
		align 16
	mmap_file_ro:
		frame save rbx, rdi, r12, r13, r14, outargs 64, locals(sz: u64) align 16
			mov rbx, rcx                    // path
			mov r12, rdx                    // max_sz
			mov r13, -1                     // out_addr
			xor r14d, r14d                  // out_len

			call [iat_GetFileAttributesA] // advise:contract iat_GetFileAttributesA
			cmp eax, -1
			je .mfr_done
			test eax, w32.FILE_ATTRIBUTE_DIRECTORY
			jnz .mfr_done

			mov rcx, rbx
			mov edx, w32.GENERIC_READ
			mov r8d, w32.FILE_SHARE_READ | w32.FILE_SHARE_WRITE | w32.FILE_SHARE_DELETE
			xor r9d, r9d
			mov dword [rsp + 32], w32.OPEN_EXISTING
			mov dword [rsp + 40], w32.FILE_ATTRIBUTE_NORMAL
			mov qword [rsp + 48], 0
			call [iat_CreateFileA] // advise:contract iat_CreateFileA
			cmp rax, -1
			je .mfr_done
			mov rbx, rax                    // hFile

			mov qword [rsp + frame.sz], 0
			mov rcx, rbx
			lea rdx, [rsp + frame.sz]
			call [iat_GetFileSizeEx] // advise:contract iat_GetFileSizeEx
			test eax, eax
			jz .mfr_close_f

			mov rax, [rsp + frame.sz]
			test rax, rax
			jz .mfr_empty
			test r12, r12
			jz .mfr_do_map
			cmp rax, r12
			ja .mfr_close_f

		.mfr_do_map:
			mov r14, rax
			mov rcx, rbx
			xor edx, edx
			mov r8d, w32.PAGE_READONLY
			xor r9d, r9d
			mov dword [rsp + 32], 0
			mov qword [rsp + 40], 0
			call [iat_CreateFileMappingA] // advise:contract iat_CreateFileMappingA
			test rax, rax
			jz .mfr_fail_f
			mov rdi, rax                    // hMap

			mov rcx, rdi
			mov edx, _FILE_MAP_READ
			xor r8d, r8d
			xor r9d, r9d
			mov [rsp + 32], r14
			call [iat_MapViewOfFile] // advise:contract iat_MapViewOfFile
			mov r13, rax
			mov rcx, rdi
			call [iat_CloseHandle] // advise:contract iat_CloseHandle
			test r13, r13
			jnz .mfr_close_f
		.mfr_fail_f:
			mov r13, -1
			xor r14d, r14d
			jmp .mfr_close_f
		.mfr_empty:
			xor r13d, r13d
			xor r14d, r14d
		.mfr_close_f:
			mov rcx, rbx
			call [iat_CloseHandle] // advise:contract iat_CloseHandle
		.mfr_done:
			mov rax, r13
			mov rdx, r14
		end
		ret

		// unmap_file_ro(rcx=addr, rdx=len_ignored) -> rax=0 or -1
		align 16
	unmap_file_ro:
		test rcx, rcx
		jz .um_ok
		frame outargs 32 align 16
			call [iat_UnmapViewOfFile] // advise:contract iat_UnmapViewOfFile
			test eax, eax
			jz .um_err
			xor eax, eax
			jmp .um_ret
		.um_err:
			mov rax, -1
		.um_ret:
		end
		ret
	.um_ok:
		xor eax, eax
		ret

		// dir_walk_close(rcx=w)
		align 16
	dir_walk_close:
		test rcx, rcx
		jz .dwc_ret
		frame save rbx, r12, r13, outargs 32 align 16
			mov rbx, rcx                    // w
			mov r12d, [rbx + DirWalker.depth]
			mov r13, [rbx + DirWalker.frames_ptr]
			test r13, r13
			jz .dwc_zero
		.dwc_lp:
			test r12d, r12d
			jz .dwc_zero
			sub r12d, 1
			mov rax, r12
			shl rax, 4
			mov rcx, [r13 + rax + _Win32WalkFrame.find_h]
			test rcx, rcx
			jz .dwc_lp
			cmp rcx, -1
			je .dwc_lp
			call [iat_FindClose] // advise:contract iat_FindClose
			jmp .dwc_lp
		.dwc_zero:
			mov dword [rbx + DirWalker.depth], 0
			mov dword [rbx + DirWalker.dent_pos], 0
			mov dword [rbx + DirWalker.dent_len], 0
		end
	.dwc_ret:
		ret

		// dir_walk_init(rcx=w, rdx=root_path, r8=scratch, r9=scratch_cap, [rsp+40]=max_depth) -> rax=0 or -1
		align 16
	dir_walk_init:
		mov r10, [rsp + 40]                 // 5th arg: max_depth
		frame save rbx, rdi, rsi, r12, r13, r14, outargs 32, locals(root_len: u64, max_depth: u64, path_cap: u64) align 16
			mov rbx, rcx                    // w
			mov r12, rdx                    // root
			mov r13, r8                     // scratch
			mov r14, r9                     // scratch_cap
			mov [rsp + frame.max_depth], r10

			test rbx, rbx
			jz .dwi_err
			mov qword [rbx + DirWalker.frames_ptr], 0
			mov dword [rbx + DirWalker.depth], 0
			mov dword [rbx + DirWalker.dent_pos], 0
			mov dword [rbx + DirWalker.dent_len], 0

			test r12, r12
			jz .dwi_err
			test r13, r13
			jz .dwi_err
			test r10, r10
			jz .dwi_err

			mov rcx, r12
			call [iat_GetFileAttributesA] // advise:contract iat_GetFileAttributesA
			cmp eax, -1
			je .dwi_err
			test eax, w32.FILE_ATTRIBUTE_DIRECTORY
			jz .dwi_err

			xor r9d, r9d
		.dwi_len_lp:
			cmp byte [r12 + r9], 0
			je .dwi_len_done
			add r9, 1
			jmp .dwi_len_lp
		.dwi_len_done:
			test r9, r9
			jz .dwi_err
		.dwi_trim_lp:
			cmp r9, 1
			jbe .dwi_trim_done
			mov al, [r12 + r9 - 1]
			cmp al, '/'
			je .dwi_trim_do
			cmp al, '\\'
			jne .dwi_trim_done
		.dwi_trim_do:
			sub r9, 1
			jmp .dwi_trim_lp
		.dwi_trim_done:
			mov [rsp + frame.root_len], r9

			lea rdi, [r13 + 7]
			and rdi, -8                     // frames_p
			mov r10, rdi
			sub r10, r13                    // pad
			cmp r10, r14
			jae .dwi_err
			mov r8, [rsp + frame.max_depth]
			cmp r8, 0x08000000
			ja .dwi_err

			mov r11, r14
			sub r11, r10                    // rem after pad
			mov rcx, r8
			shl rcx, 4                      // max_depth * 16
			cmp rcx, r11
			jae .dwi_err
			sub r11, rcx                    // rem after frames
			lea rsi, [rdi + rcx]            // dent_p
			mov eax, w32.Win32FindDataA.SIZE
			cmp r11, rax
			jbe .dwi_err
			sub r11, rax                    // path_cap
			lea rdx, [rsi + rax]            // path_p
			lea rcx, [r9 + 4]
			cmp r11, rcx
			jb .dwi_err
			mov [rsp + frame.path_cap], r11

			// Copy root_path into path_p
			xor ecx, ecx
		.dwi_cp:
			cmp rcx, r9
			jae .dwi_cp_done
			mov al, [r12 + rcx]
			mov [rdx + rcx], al
			add rcx, 1
			jmp .dwi_cp
		.dwi_cp_done:
			mov byte [rdx + r9], 0

			mov qword [rdi + _Win32WalkFrame.find_h], 0
			mov [rdi + _Win32WalkFrame.path_len], r9d
			mov dword [rdi + _Win32WalkFrame._pad], 0
			mov [rbx + DirWalker.frames_ptr], rdi
			mov [rbx + DirWalker.dent_buf], rsi
			mov [rbx + DirWalker.path_buf], rdx
			mov dword [rbx + DirWalker.dent_cap], w32.Win32FindDataA.SIZE
			mov dword [rbx + DirWalker.dent_len], 0
			mov dword [rbx + DirWalker.dent_pos], 0
			mov eax, [rsp + frame.path_cap]
			mov [rbx + DirWalker.path_cap], eax
			mov dword [rbx + DirWalker.depth], 1
			mov eax, [rsp + frame.max_depth]
			mov [rbx + DirWalker.max_depth], eax
			xor eax, eax
			jmp .dwi_done
		.dwi_err:
			mov rax, -1
		.dwi_done:
		end
		ret

		// dir_walk_next(rcx=w, rdx=out) -> rax=1 (entry), 0 (done), or -1 (error)
		align 16
	dir_walk_next:
		frame save rbx, rdi, rsi, r12, r13, r14, outargs 32, locals(cur_depth: u64) align 16
			mov rbx, rcx                    // w
			mov rdi, rdx                    // out
			test rbx, rbx
			jz .dwn_err
			test rdi, rdi
			jz .dwn_err

		.dwn_loop:
			mov eax, [rbx + DirWalker.depth]
			test eax, eax
			jz .dwn_eof
			mov [rsp + frame.cur_depth], rax
			sub rax, 1
			shl rax, 4
			mov r12, [rbx + DirWalker.frames_ptr]
			add r12, rax                    // cur_frame
			mov rsi, [r12 + _Win32WalkFrame.find_h]
			mov r13d, [r12 + _Win32WalkFrame.path_len]
			mov r14, [rbx + DirWalker.dent_buf]

			test rsi, rsi
			jnz .dwn_next

			// Open directory with "<prefix>/*"
			mov r8, [rbx + DirWalker.path_buf]
			mov r9d, [rbx + DirWalker.path_cap]
			lea rax, [r13 + 3]
			cmp rax, r9
			ja .dwn_close_err
			mov byte [r8 + r13], '/'
			mov byte [r8 + r13 + 1], '*'
			mov byte [r8 + r13 + 2], 0

			mov rcx, r8
			mov rdx, r14
			call [iat_FindFirstFileA] // advise:contract iat_FindFirstFileA
			mov r8, [rbx + DirWalker.path_buf]
			mov byte [r8 + r13], 0
			cmp rax, -1
			je .dwn_pop_only
			mov [r12 + _Win32WalkFrame.find_h], rax
			jmp .dwn_got_entry

		.dwn_next:
			mov rcx, rsi
			mov rdx, r14
			call [iat_FindNextFileA] // advise:contract iat_FindNextFileA
			test eax, eax
			jnz .dwn_got_entry
			mov rcx, rsi
			call [iat_FindClose] // advise:contract iat_FindClose
		.dwn_pop_only:
			mov rax, [rsp + frame.cur_depth]
			sub eax, 1
			mov [rbx + DirWalker.depth], eax
			jmp .dwn_loop

		.dwn_got_entry:
			lea rsi, [r14 + w32.Win32FindDataA.file_name]
			cmp byte [rsi], '.'
			jne .dwn_nm_len
			cmp byte [rsi + 1], 0
			je .dwn_loop
			cmp byte [rsi + 1], '.'
			jne .dwn_nm_len
			cmp byte [rsi + 2], 0
			je .dwn_loop

		.dwn_nm_len:
			xor ecx, ecx
		.dwn_nl_lp:
			cmp byte [rsi + rcx], 0
			je .dwn_nl_done
			add rcx, 1
			jmp .dwn_nl_lp
		.dwn_nl_done:
			mov r8, [rbx + DirWalker.path_buf]
			mov r9d, [rbx + DirWalker.path_cap]
			lea r10, [r13 + rcx + 1]        // full_len
			lea rax, [r10 + 1]
			cmp rax, r9
			ja .dwn_close_err

			mov byte [r8 + r13], '/'
			lea r11, [r13 + 1]
			xor edx, edx
		.dwn_cp:
			cmp rdx, rcx
			jae .dwn_cp_done
			mov al, [rsi + rdx]
			mov [r8 + r11], al
			add rdx, 1
			add r11, 1
			jmp .dwn_cp
		.dwn_cp_done:
			mov byte [r8 + r11], 0

			mov eax, [r14 + w32.Win32FindDataA.file_attributes]
			test eax, _FILE_ATTRIBUTE_REPARSE_POINT
			jnz .dwn_is_lnk
			test eax, w32.FILE_ATTRIBUTE_DIRECTORY
			jnz .dwn_is_dir
			mov ecx, _DT_REG
			jmp .dwn_fill
		.dwn_is_lnk:
			mov ecx, _DT_LNK
			jmp .dwn_fill
		.dwn_is_dir:
			mov ecx, _DT_DIR
		.dwn_fill:
			mov [rdi + DirWalkEntry.path_ptr], r8
			mov [rdi + DirWalkEntry.path_len], r10d
			mov [rdi + DirWalkEntry.d_type], cl
			mov rax, [rsp + frame.cur_depth]
			lea edx, [rax - 1]
			mov [rdi + DirWalkEntry.depth], dl
			mov word [rdi + DirWalkEntry._pad], 0
			mov qword [rdi + DirWalkEntry.d_ino], 0

			cmp ecx, _DT_DIR
			jne .dwn_ret1
			mov edx, [rbx + DirWalker.max_depth]
			cmp rax, rdx
			jae .dwn_ret1
			mov r8, [rbx + DirWalker.frames_ptr]
			mov r9, rax
			shl r9, 4
			mov qword [r8 + r9 + _Win32WalkFrame.find_h], 0
			mov [r8 + r9 + _Win32WalkFrame.path_len], r10d
			mov dword [r8 + r9 + _Win32WalkFrame._pad], 0
			add eax, 1
			mov [rbx + DirWalker.depth], eax

		.dwn_ret1:
			mov eax, 1
			jmp .dwn_done
		.dwn_eof:
			xor eax, eax
			jmp .dwn_done
		.dwn_close_err:
			mov rcx, rbx
			call dir_walk_close
		.dwn_err:
			mov rax, -1
		.dwn_done:
		end
		ret

	else
		assert 0
end

end

// ============================================================================
// IAT Callback Contracts & Composable PE32+ Import Regions for KERNEL32.dll
// ============================================================================
contract iat_CreateFileA
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_CloseHandle
	callback
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_ReadFile
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_WriteFile
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_SetFilePointerEx
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_FlushFileBuffers
	callback
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_SetEndOfFile
	callback
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_LockFileEx
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_UnlockFileEx
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_GetFileSizeEx
	callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_CreateFileMappingA
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_MapViewOfFile
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_UnmapViewOfFile
	callback
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_CreateEventA
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_GetOverlappedResult
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_GetLastError
	callback
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_GetFileAttributesA
	callback
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_DeleteFileA
	callback
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_MoveFileExA
	callback
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_CreateDirectoryA
	callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_RemoveDirectoryA
	callback
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_GetCurrentDirectoryA
	callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_SetCurrentDirectoryA
	callback
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_GetTempPathA
	callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_FindFirstFileA
	callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_FindNextFileA
	callback
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end
contract iat_FindClose
	callback
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile, flags
	stack_max 0
	stack_net 0
end

dll_import wfs, "KERNEL32.dll"
	CreateFileA
	CloseHandle
	ReadFile
	WriteFile
	SetFilePointerEx
	FlushFileBuffers
	SetEndOfFile
	LockFileEx
	UnlockFileEx
	GetFileSizeEx
	GetFileInformationByHandle
	GetFileInformationByHandleEx
	CreateFileW
	CreateSymbolicLinkW
	GetFinalPathNameByHandleW
	DeviceIoControl
	LocalAlloc
	LocalFree
	WideCharToMultiByte
	MultiByteToWideChar
	CreateFileMappingA
	MapViewOfFile
	UnmapViewOfFile
	CreateEventA
	GetOverlappedResult
	GetLastError
	GetFileAttributesA
	DeleteFileA
	MoveFileExA
	CreateDirectoryA
	RemoveDirectoryA
	GetCurrentDirectoryA
	SetCurrentDirectoryA
	GetTempPathA
	FindFirstFileA
	FindNextFileA
	FindClose
end

region iat, align=8
	emit wfs_iat
	emit nt_iat
end

region idt, align=4
	emit wfs_idt
	emit nt_idt
end

region rdata, align=8
	emit wfs_rdata
	emit nt_rdata
end
