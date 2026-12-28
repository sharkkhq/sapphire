#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_std_os_fs_io_hydro.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Check std/os/fs.hydro and std/os/io.hydro contracts (sysv_x64, aapcs64) ==="
"$HYDRO" check std/os/fs.hydro
"$HYDRO" check std/os/io.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --failures-only --check-unemitted std/os/fs.hydro
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --failures-only --check-unemitted std/os/io.hydro
echo "  PASS: fs.hydro and io.hydro contracts proven on sysv_x64 and aapcs64"

echo "=== 2. Build fixture directories ==="
FIX_DIR="$TMP/enum_dir"
EMPTY_DIR="$TMP/empty_dir"
MISSING_DIR="$TMP/does_not_exist"
mkdir -p "$FIX_DIR/sub_dir" "$EMPTY_DIR"

# Nested file inside subdirectory — nonrecursive iteration must NEVER see this
printf 'nested' > "$FIX_DIR/sub_dir/nested_secret_file.txt"

# 64 files with long ~100-byte names to force many getdents64 refills in a 1024-byte scratch buffer
LONG_PAD="0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnop"
for i in $(seq -w 1 64); do
	printf 'x' > "$FIX_DIR/long_entry_${i}_${LONG_PAD}.dat"
done

# One extra-long 140-byte filename to verify long name handling and undersized path_buf error
EXTRA_LONG="very_long_filename_${LONG_PAD}_0123456789_end.txt"
printf 'long' > "$FIX_DIR/$EXTRA_LONG"

# Symlinks (to regular file and to subdirectory — must be reported as Symlink and never followed)
ln -s "$FIX_DIR/sub_dir/nested_secret_file.txt" "$FIX_DIR/link_to_file"
ln -s "$FIX_DIR/sub_dir" "$FIX_DIR/link_to_dir"

echo "=== 3. Write Hydro-only test fixture for std/os/fs.hydro + std/os/io.hydro ==="
cat <<'EOF' > "$TMP/fs_io_test.hydro"
module_version 1, 0, 0

import "std/os/fs.hydro" as osfs
import "std/os/io.hydro" as osio
import "std/os/fs.asm" as rawfs

region text

function _streq(a: *const u8, a_len: usize, b: *const u8, b_len: usize): bool
	if a_len ~= b_len then
		return false
	end
	local i: usize = 0
	while i < a_len do
		if a[i] ~= b[i] then
			return false
		end
		i = i + 1
	end
	return true
end

function _starts_with(a: *const u8, a_len: usize, pfx: *const u8, pfx_len: usize): bool
	if a_len < pfx_len then
		return false
	end
	local i: usize = 0
	while i < pfx_len do
		if a[i] ~= pfx[i] then
			return false
		end
		i = i + 1
	end
	return true
end

export function test_fs_dir(fix_dir: *const u8, empty_dir: *const u8, missing_dir: *const u8): i64
	local iter: osfs.DirIter
	local entry: osfs.DirEntry

	// 1. Undersized scratch on dir_open -> BufferTooSmall + safe cleanup
	local tiny_scratch: [64]u8
	local st = osfs.dir_open(&iter, fix_dir, &tiny_scratch[0], 64)
	if st ~= osfs.DirStatus.BufferTooSmall then
		return 10
	end
	if osfs.dir_last_error(&iter) >= 0 then
		return 11
	end
	osfs.dir_close(&iter)

	// 2. Nonexistent directory -> IoError + safe cleanup
	local scratch: [1024]u8
	st = osfs.dir_open(&iter, missing_dir, &scratch[0], 1024)
	if st ~= osfs.DirStatus.IoError then
		return 12
	end
	if osfs.dir_last_error(&iter) >= 0 then
		return 13
	end
	osfs.dir_close(&iter)

	// 3. Empty directory -> immediate End (reusing same DirIter & scratch after failures)
	st = osfs.dir_open(&iter, empty_dir, &scratch[0], 1024)
	if st ~= osfs.DirStatus.Ok then
		return 14
	end
	st = osfs.dir_next(&iter, &entry)
	if st ~= osfs.DirStatus.End then
		osfs.dir_close(&iter)
		return 15
	end
	osfs.dir_close(&iter)

	// 4. Undersized path buffer during dir_next -> BufferTooSmall + automatic cleanup
	//    Compute root_len so scratch fits frames(8) + dent_buf(280) + root_len + 40,
	//    which is enough for dir_open but too small for our 140-byte filename.
	local root_len: usize = 0
	while fix_dir[root_len] ~= 0 do
		root_len = root_len + 1
	end
	local small_cap: usize = 8 + 280 + root_len + 40
	if small_cap > 1024 then
		return 16
	end
	st = osfs.dir_open(&iter, fix_dir, &scratch[0], small_cap)
	if st ~= osfs.DirStatus.Ok then
		return 17
	end
	local saw_too_small: bool = false
	local guard: u32 = 0
	while guard < 200 do
		guard = guard + 1
		st = osfs.dir_next(&iter, &entry)
		if st == osfs.DirStatus.BufferTooSmall then
			saw_too_small = true
			break
		elseif st == osfs.DirStatus.End then
			break
		elseif st ~= osfs.DirStatus.Entry then
			osfs.dir_close(&iter)
			return 18
		end
	end
	if not saw_too_small then
		osfs.dir_close(&iter)
		return 19
	end
	// Iterator must already be closed after BufferTooSmall; subsequent dir_next -> End, dir_close safe
	st = osfs.dir_next(&iter, &entry)
	if st ~= osfs.DirStatus.End then
		osfs.dir_close(&iter)
		return 20
	end
	osfs.dir_close(&iter)

	// 5. Full nonrecursive enumeration over multiple refills (1024-byte scratch -> ~480-byte dent_buf)
	st = osfs.dir_open(&iter, fix_dir, &scratch[0], 1024)
	if st ~= osfs.DirStatus.Ok then
		return 21
	end
	local total: u32 = 0
	local long_files: u32 = 0
	local saw_extra_long: u32 = 0
	local saw_sub_dir: u32 = 0
	local saw_link_file: u32 = 0
	local saw_link_dir: u32 = 0

	while true do
		st = osfs.dir_next(&iter, &entry)
		if st == osfs.DirStatus.End then
			break
		end
		if st ~= osfs.DirStatus.Entry then
			osfs.dir_close(&iter)
			return 22
		end
		total = total + 1

		// Name must be non-empty, NUL-terminated at name_len, and never "." or ".."
		if entry.name_len == 0 or entry.name_ptr[entry.name_len] ~= 0 then
			osfs.dir_close(&iter)
			return 23
		end
		if entry.name_len == 1 and entry.name_ptr[0] == 46 then
			osfs.dir_close(&iter)
			return 24
		end
		if entry.name_len == 2 and entry.name_ptr[0] == 46 and entry.name_ptr[1] == 46 then
			osfs.dir_close(&iter)
			return 25
		end
		// Path must be NUL-terminated and strictly longer than name
		if entry.path_len <= entry.name_len or entry.path_ptr[entry.path_len] ~= 0 then
			osfs.dir_close(&iter)
			return 26
		end

		// Must NEVER see nested_secret_file.txt (would mean recursive descent!)
		if _streq(entry.name_ptr, entry.name_len, "nested_secret_file.txt", 22) then
			osfs.dir_close(&iter)
			return 27
		end

		if _starts_with(entry.name_ptr, entry.name_len, "long_entry_", 11) then
			if entry.kind ~= osfs.EntryKind.File and entry.kind ~= osfs.EntryKind.Unknown then
				osfs.dir_close(&iter)
				return 28
			end
			if entry.name_len < 100 then
				osfs.dir_close(&iter)
				return 29
			end
			long_files = long_files + 1
		elseif _starts_with(entry.name_ptr, entry.name_len, "very_long_filename_", 19) then
			if entry.name_len < 120 then
				osfs.dir_close(&iter)
				return 30
			end
			saw_extra_long = saw_extra_long + 1
		elseif _streq(entry.name_ptr, entry.name_len, "sub_dir", 7) then
			if entry.kind ~= osfs.EntryKind.Dir and entry.kind ~= osfs.EntryKind.Unknown then
				osfs.dir_close(&iter)
				return 31
			end
			saw_sub_dir = saw_sub_dir + 1
		elseif _streq(entry.name_ptr, entry.name_len, "link_to_file", 12) then
			if entry.kind ~= osfs.EntryKind.Symlink and entry.kind ~= osfs.EntryKind.Unknown then
				osfs.dir_close(&iter)
				return 32
			end
			saw_link_file = saw_link_file + 1
		elseif _streq(entry.name_ptr, entry.name_len, "link_to_dir", 11) then
			if entry.kind ~= osfs.EntryKind.Symlink and entry.kind ~= osfs.EntryKind.Unknown then
				osfs.dir_close(&iter)
				return 33
			end
			saw_link_dir = saw_link_dir + 1
		end
	end
	osfs.dir_close(&iter)

	// Expect exactly 64 long_entry_* + 1 extra_long + 1 sub_dir + 2 symlinks = 68 entries
	if long_files ~= 64 or saw_extra_long ~= 1 or saw_sub_dir ~= 1 or saw_link_file ~= 1 or saw_link_dir ~= 1 or total ~= 68 then
		return 34
	end
	return 0
end

export function test_io_pipe(): i64
	local fds: [2]i32
	if rawfs.pipe2(&fds[0], 0) ~= 0 then
		return 50
	end

	local rfd: osio.Fd
	local wfd: osio.Fd
	osio.fd_init(&rfd, fds[0] as i64)
	osio.fd_init(&wfd, fds[1] as i64)

	// 1. CLOEXEC inheritance control
	if osio.set_cloexec(&rfd, true) ~= osio.IoStatus.Ok then
		return 51
	end
	local cst, cval = osio.is_cloexec(&rfd)
	if cst ~= osio.IoStatus.Ok or not cval then
		return 52
	end
	if osio.set_cloexec(&rfd, false) ~= osio.IoStatus.Ok then
		return 53
	end
	local cst2, cval2 = osio.is_cloexec(&rfd)
	if cst2 ~= osio.IoStatus.Ok or cval2 then
		return 54
	end

	// 2. Non-blocking flag control
	if osio.set_nonblocking(&rfd, true) ~= osio.IoStatus.Ok then
		return 55
	end
	local nst, nval = osio.is_nonblocking(&rfd)
	if nst ~= osio.IoStatus.Ok or not nval then
		return 56
	end
	if osio.set_nonblocking(&wfd, true) ~= osio.IoStatus.Ok then
		return 57
	end

	// 3. Empty non-blocking pipe -> WouldBlock (distinct from Eof!)
	local rbuf: [32]u8
	local rst, rn = osio.read(&rfd, &rbuf[0], 16)
	if rst ~= osio.IoStatus.WouldBlock or rn ~= 0 then
		return 58
	end

	// 4. Zero-byte read -> Ok with count 0 (never Eof)
	local zst, zn = osio.read(&rfd, &rbuf[0], 0)
	if zst ~= osio.IoStatus.Ok or zn ~= 0 then
		return 59
	end

	// 5. Partial I/O counts preserved across reads
	local payload: [10]u8
	payload[0] = 65
	payload[1] = 66
	payload[2] = 67
	payload[3] = 68
	payload[4] = 69
	payload[5] = 70
	payload[6] = 71
	payload[7] = 72
	payload[8] = 73
	payload[9] = 74

	local wst, wn = osio.write(&wfd, &payload[0], 10)
	if wst ~= osio.IoStatus.Ok or wn ~= 10 then
		return 60
	end

	// Read first 4 bytes
	local rst1, rn1 = osio.read(&rfd, &rbuf[0], 4)
	if rst1 ~= osio.IoStatus.Ok or rn1 ~= 4 then
		return 61
	end
	// Ask for 16 bytes when only 6 remain -> partial count 6 preserved
	local rst2, rn2 = osio.read(&rfd, &rbuf[4], 16)
	if rst2 ~= osio.IoStatus.Ok or rn2 ~= 6 then
		return 62
	end
	local idx: usize = 0
	while idx < 10 do
		if rbuf[idx] ~= payload[idx] then
			return 63
		end
		idx = idx + 1
	end
	// Pipe empty again -> WouldBlock
	local rst3, rn3 = osio.read(&rfd, &rbuf[0], 8)
	if rst3 ~= osio.IoStatus.WouldBlock or rn3 ~= 0 then
		return 64
	end

	// 6. Fill non-blocking pipe until write returns WouldBlock (and possibly a partial write)
	local chunk: [4096]u8
	local filled: usize = 0
	local saw_write_wouldblock: bool = false
	local witer: u32 = 0
	while witer < 512 do
		witer = witer + 1
		local fwst, fwn = osio.write(&wfd, &chunk[0], 4096)
		if fwst == osio.IoStatus.WouldBlock then
			saw_write_wouldblock = true
			break
		elseif fwst == osio.IoStatus.Ok and fwn > 0 then
			filled = filled + (fwn as usize)
		else
			return 65
		end
	end
	if not saw_write_wouldblock or filled == 0 then
		return 66
	end

	// Drain all written bytes
	local drained: usize = 0
	while drained < filled do
		local drst, drn = osio.read(&rfd, &chunk[0], 4096)
		if drst == osio.IoStatus.Ok and drn > 0 then
			drained = drained + (drn as usize)
		else
			return 67
		end
	end

	// 7. Close write end -> double-close is InvalidArg, read returns Eof (distinct from WouldBlock!)
	if osio.close(&wfd) ~= osio.IoStatus.Ok then
		return 68
	end
	if osio.close(&wfd) ~= osio.IoStatus.InvalidArg then
		return 69
	end
	local eof_st, eof_n = osio.read(&rfd, &rbuf[0], 16)
	if eof_st ~= osio.IoStatus.Eof or eof_n ~= 0 then
		return 70
	end
	if osio.close(&rfd) ~= osio.IoStatus.Ok then
		return 71
	end

	return 0
end

end
EOF

"$HYDRO" check "$TMP/fs_io_test.hydro"

cat <<EOF > "$TMP/driver.asm"
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/fs.asm" as rawfs
import "std/os/io.asm" as rawio
import "std/os/fs.hydro" as osfs
import "std/os/io.hydro" as osio
import "$TMP/fs_io_test.hydro" as tmod

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let code @ abi.s0

		addr.near @a0, str_fix_dir
		addr.near @a1, str_empty_dir
		addr.near @a2, str_missing_dir
		invoke tmod.test_fs_dir
		if r0 ~= 0 then
			code := r0
			goto .exit
		end

		invoke tmod.test_io_pipe
		code := r0

	.exit:
		a0 := code
		sys_trap sys.SYS_EXIT
	end

emit tmod.text
emit tmod.rodata
emit osfs.text
emit osio.text
emit rawfs.text
emit rawio.text

str_fix_dir:
	byte "$FIX_DIR", 0
str_empty_dir:
	byte "$EMPTY_DIR", 0
str_missing_dir:
	byte "$MISSING_DIR", 0

text_end:
align 0x1000
mem_end:
EOF

echo "=== 4. Build & run on Linux sysv_x64 ==="
"$SAPPHIRE" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/test_x64"
	echo "  PASS: sysv_x64 runtime test"
else
	echo "  SKIP: sysv_x64 runner unavailable"
fi

echo "=== 5. Build & run on Linux aapcs64 ==="
"$SAPPHIRE" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ -n "$A64_QEMU" ] || [ "$HOST_ARCH" = "aarch64" ]; then
	run_a64 "$TMP/test_a64"
	echo "  PASS: aapcs64 runtime test"
else
	echo "  SKIP: aapcs64 runner unavailable"
fi

echo "ALL PASS: test_std_os_fs_io_hydro.sh"
