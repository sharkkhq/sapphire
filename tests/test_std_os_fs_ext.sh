#!/usr/bin/env bash
# tests/test_std_os_fs_ext.sh — Cross-OS std/os/fs.asm Unified Facade, Win64 Parity,
# 6-ABI Pin-Safe Contracts, Hydro FFI Interop & Dual-Arch Runtime Suite (Issue #137)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
HYDRO="$(realpath "${HYDRO:-$ROOT/hydro}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_os_fs_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee Across All 6 OS ABIs ==="
cat > "$TMP/imp_fs.asm" <<'EOF'
import "std/os/fs.asm" as os_fs
EOF

for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_fs.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/os/fs.asm import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: std/os/fs.asm emits 0 bytes on import across all 6 ABIs."

echo "=== 2. Direct --contracts --lint --fmt --pin-safe Checks ==="
"$SAPPHIRE" check --target aapcs64,darwin_a64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/fs.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/linux_fs.asm"
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/darwin_fs.asm"
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/win32_fs.asm"
echo "PASS: Direct --contracts --lint --fmt --pin-safe gates passed with 0 findings."

echo "=== 3. Combined 6-ABI Pin-Safe Contract Proof ==="
cat > "$TMP/pin_all6.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, darwin_x64:r15, win64_x64:r15, win64_a64:x28
import "std/os/fs.asm" as os_fs

if_abi darwin
	org 0x100000000
elseif_abi win64
	org 0x1000
else
	org 0x400000
end

emit os_fs.text
if_abi win64
	emit os_fs.iat
	emit os_fs.idt
	emit os_fs.rdata
end
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts "$TMP/pin_all6.asm" > "$TMP/pin_all6.out"
grep -E '^(# target:|# check summary:)' "$TMP/pin_all6.out"
if grep -qE '([1-9][0-9]* violated|[1-9][0-9]* unproven|[1-9][0-9]* findings)' "$TMP/pin_all6.out"; then
	cat "$TMP/pin_all6.out"
	echo "FAIL: 6-ABI pin-safe contract proof had violations/unproven/findings"
	exit 1
fi
echo "PASS: Combined 6-ABI pin-safe contract proof passed (0 violated, 0 unproven, 0 findings)."

echo "=== 4. Hydro FFI Interop Check (import std/os/fs.asm as osfs) ==="
cat > "$TMP/fs_hydro_check.hydro" <<'EOF'
import "std/os/fs.asm" as osfs

region text
	export function exercise_fs(path: *const u8, path2: *const u8, dir_path: *const u8, buf: *u8, scratch: *u8): i64
		local mk: i64 = osfs.mkdir(dir_path, 493 as u32)
		local isd: i64 = osfs.is_dir(dir_path)
		local ex: u64 = osfs.exists(dir_path)
		local fd: i64 = osfs.open_rw_create(path)
		local nw: isize = osfs.write(fd, buf as *const u8, 4 as usize)
		local pw: isize = osfs.pwrite(fd, buf as *const u8, 4 as usize, 4 as u64)
		local pr: isize = osfs.pread(fd, buf, 4 as usize, 0 as u64)
		local sk: i64 = osfs.seek(fd, 0 as i64, 0 as u32)
		local tr: i64 = osfs.ftruncate(fd, 8 as u64)
		local fl: i64 = osfs.flush(fd)
		local fd2: i64 = osfs.fdatasync(fd)
		local lk: i64 = osfs.flock(fd, 1 as u32)
		local hsz: i64 = osfs.handle_size(fd)
		local cl: i64 = osfs.close(fd)
		local fsz: i64 = osfs.file_size(path)
		local fd_tr: i64 = osfs.open_write_trunc(path2)
		local _c2: i64 = osfs.close(fd_tr)
		local fd_ro: i64 = osfs.open_ro(path)
		local nr: isize = osfs.read(fd_ro, buf, 4 as usize)
		local _c3: i64 = osfs.close(fd_ro)
		local wa: i64 = osfs.write_file_all(path2, buf as *const u8, 4 as usize)
		local rb: isize = osfs.read_file_buf(path2, buf, 16 as usize)
		local maddr: i64, mlen: u64 = osfs.mmap_file_ro(path, 0 as usize)
		local um: i64 = osfs.unmap_file_ro(maddr as u64, mlen as usize)
		local rn: i64 = osfs.rename(path2, path)
		local rm: i64 = osfs.remove(path)
		local rd: i64 = osfs.rmdir(dir_path)
		return mk + isd + (ex as i64) + (nw as i64) + (pw as i64) + (pr as i64) + sk + tr + fl + fd2 + lk + hsz + cl + fsz + (nr as i64) + wa + (rb as i64) + um + rn + rm + rd
	end
end
EOF

HYDRO_OUT="$("$HYDRO" check "$TMP/fs_hydro_check.hydro" 2>&1)"
echo "hydro check: $HYDRO_OUT"
if ! echo "$HYDRO_OUT" | grep -q 'ok'; then
	echo "FAIL: hydro check did not report ok"
	exit 1
fi
echo "PASS: ./hydro check importing std/os/fs.asm passed."

echo "=== 5. Dual-Arch (sysv_x64 & aapcs64) Runtime Suite Using ONLY std/os/fs.asm ==="
cat > "$TMP/fs_runtime.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/os/fs.asm" as os_fs

if_arch x86
	_SYS_EXIT_GROUP = 231
elseif_arch aarch64
	_SYS_EXIT_GROUP = 94
end

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit os_fs.text

contract fail_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

align 16
fail_exit:
	do
		sys_trap _SYS_EXIT_GROUP
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, rv1 @ abi.ret1, t0 @ abi.t0
		let fd @ abi.s0, maddr @ abi.s1, mlen @ abi.s2, cnt @ abi.s3

		frame locals(rbuf: u8[64], dw: os_fs.DirWalker, de: os_fs.DirWalkEntry, scratch: u8[2048]), align 16
			// 1. mkdir + is_dir + exists
			addr.near @a0, s_dir
			a1 = 0x1ed
			invoke os_fs.mkdir
			if rv ~= 0 then
				a0 = 1
				invoke fail_exit
			end

			addr.near @a0, s_dir
			invoke os_fs.exists
			if rv ~= 1 then
				a0 = 2
				invoke fail_exit
			end

			addr.near @a0, s_dir
			invoke os_fs.is_dir
			if rv ~= 1 then
				a0 = 3
				invoke fail_exit
			end

			addr.near @a0, s_missing
			invoke os_fs.exists
			if rv ~= 0 then
				a0 = 4
				invoke fail_exit
			end

			addr.near @a0, s_missing
			invoke os_fs.is_dir
			if rv ~= 0 then
				a0 = 5
				invoke fail_exit
			end

			// 2. open_rw_create + write + seek + pwrite + pread + ftruncate + flush + fdatasync + handle_size + close
			addr.near @a0, s_f1
			invoke os_fs.open_rw_create
			if rv <s 0 then
				a0 = 6
				invoke fail_exit
			end
			fd = rv

			a0 = fd
			addr.near @a1, s_payload
			a2 = 12
			invoke os_fs.write
			if rv ~= 12 then
				a0 = 7
				invoke fail_exit
			end

			// Seek to 2
			a0 = fd
			a1 = 2
			a2 = os_fs.SEEK_SET
			invoke os_fs.seek
			if rv ~= 2 then
				a0 = 8
				invoke fail_exit
			end

			// pwrite "WORLD!" at offset 6
			a0 = fd
			addr.near @a1, s_patch
			a2 = 6
			a3 = 6
			invoke os_fs.pwrite
			if rv ~= 6 then
				a0 = 9
				invoke fail_exit
			end

			// Verify cursor still at 2
			a0 = fd
			a1 = 0
			a2 = os_fs.SEEK_CUR
			invoke os_fs.seek
			if rv ~= 2 then
				a0 = 10
				invoke fail_exit
			end

			// pread 12 bytes at offset 0 -> "hello WORLD!"
			a0 = fd
			addr_stack @a1, frame.rbuf
			a2 = 12
			a3 = 0
			invoke os_fs.pread
			if rv ~= 12 then
				a0 = 11
				invoke fail_exit
			end
			t0 = mem8[stack + frame.rbuf + 6]
			if t0 ~= 'W' then
				a0 = 12
				invoke fail_exit
			end

			// handle_size == 12
			a0 = fd
			invoke os_fs.handle_size
			if rv ~= 12 then
				a0 = 13
				invoke fail_exit
			end

			// ftruncate to 10 -> handle_size == 10
			a0 = fd
			a1 = 10
			invoke os_fs.ftruncate
			if rv ~= 0 then
				a0 = 14
				invoke fail_exit
			end
			a0 = fd
			invoke os_fs.handle_size
			if rv ~= 10 then
				a0 = 15
				invoke fail_exit
			end

			// flush + fdatasync + flock (LOCK_EX|LOCK_NB, LOCK_SH|LOCK_NB, LOCK_UN)
			a0 = fd
			invoke os_fs.flush
			if rv ~= 0 then
				a0 = 16
				invoke fail_exit
			end
			a0 = fd
			invoke os_fs.fdatasync
			if rv ~= 0 then
				a0 = 17
				invoke fail_exit
			end
			a0 = fd
			a1 = os_fs.LOCK_EX | os_fs.LOCK_NB
			invoke os_fs.flock
			if rv ~= 0 then
				a0 = 39
				invoke fail_exit
			end
			a0 = fd
			a1 = os_fs.LOCK_SH | os_fs.LOCK_NB
			invoke os_fs.flock
			if rv ~= 0 then
				a0 = 40
				invoke fail_exit
			end
			a0 = fd
			a1 = os_fs.LOCK_UN
			invoke os_fs.flock
			if rv ~= 0 then
				a0 = 41
				invoke fail_exit
			end

			a0 = fd
			invoke os_fs.close
			if rv ~= 0 then
				a0 = 18
				invoke fail_exit
			end

			// 3. file_size (path-based) == 10 and is_dir(file) == 0
			addr.near @a0, s_f1
			invoke os_fs.file_size
			if rv ~= 10 then
				a0 = 19
				invoke fail_exit
			end
			addr.near @a0, s_f1
			invoke os_fs.is_dir
			if rv ~= 0 then
				a0 = 20
				invoke fail_exit
			end

			// 4. open_ro + read + close
			addr.near @a0, s_f1
			invoke os_fs.open_ro
			if rv <s 0 then
				a0 = 21
				invoke fail_exit
			end
			fd = rv
			a0 = fd
			addr_stack @a1, frame.rbuf
			a2 = 16
			invoke os_fs.read
			if rv ~= 10 then
				a0 = 22
				invoke fail_exit
			end
			t0 = mem8[stack + frame.rbuf + 0]
			if t0 ~= 'h' then
				a0 = 23
				invoke fail_exit
			end
			t0 = mem8[stack + frame.rbuf + 9]
			if t0 ~= 'L' then
				a0 = 24
				invoke fail_exit
			end
			a0 = fd
			invoke os_fs.close
			if rv ~= 0 then
				a0 = 25
				invoke fail_exit
			end

			// 5. open_write_trunc creates/truncates s_f2, write 5 bytes
			addr.near @a0, s_f2
			invoke os_fs.open_write_trunc
			if rv <s 0 then
				a0 = 26
				invoke fail_exit
			end
			fd = rv
			a0 = fd
			addr.near @a1, s_payload
			a2 = 5
			invoke os_fs.write
			if rv ~= 5 then
				a0 = 27
				invoke fail_exit
			end
			a0 = fd
			invoke os_fs.close

			// 6. mmap_file_ro + verify bytes + unmap_file_ro
			addr.near @a0, s_f1
			a1 = 0
			invoke os_fs.mmap_file_ro
			if rv <=s 0 then
				a0 = 28
				invoke fail_exit
			end
			if rv1 ~= 10 then
				a0 = 29
				invoke fail_exit
			end
			maddr = rv
			mlen = rv1
			t0 = mem8[maddr + 6]
			if t0 ~= 'W' then
				a0 = 30
				invoke fail_exit
			end
			a0 = maddr
			a1 = mlen
			invoke os_fs.unmap_file_ro
			if rv ~= 0 then
				a0 = 31
				invoke fail_exit
			end

			// 7. dir_walk_init / dir_walk_next / dir_walk_close (expect 2 files: f1, f2)
			addr_stack @a0, frame.dw
			addr.near @a1, s_dir
			addr_stack @a2, frame.scratch
			movi @a3, 2048
			a4 = 2
			invoke os_fs.dir_walk_init
			if rv ~= 0 then
				a0 = 32
				invoke fail_exit
			end
			cnt = 0
			repeat
				addr_stack @a0, frame.dw
				addr_stack @a1, frame.de
				invoke os_fs.dir_walk_next
				if rv == 1 then
					cnt += 1
				end
			until rv <=s 0
			addr_stack @a0, frame.dw
			invoke os_fs.dir_walk_close
			if cnt ~= 2 then
				a0 = 33
				invoke fail_exit
			end

			// 8. rename + remove + rmdir
			addr.near @a0, s_f2
			addr.near @a1, s_f3
			invoke os_fs.rename
			if rv ~= 0 then
				a0 = 34
				invoke fail_exit
			end
			addr.near @a0, s_f3
			invoke os_fs.exists
			if rv ~= 1 then
				a0 = 35
				invoke fail_exit
			end
			addr.near @a0, s_f1
			invoke os_fs.remove
			if rv ~= 0 then
				a0 = 36
				invoke fail_exit
			end
			addr.near @a0, s_f3
			invoke os_fs.remove
			if rv ~= 0 then
				a0 = 37
				invoke fail_exit
			end
			addr.near @a0, s_dir
			invoke os_fs.rmdir
			if rv ~= 0 then
				a0 = 38
				invoke fail_exit
			end
		end

		a0 = 0
		sys_trap _SYS_EXIT_GROUP
	end

s_dir:     byte "$TMP/fs_ext_dir", 0
s_f1:      byte "$TMP/fs_ext_dir/one.bin", 0
s_f2:      byte "$TMP/fs_ext_dir/two.bin", 0
s_f3:      byte "$TMP/fs_ext_dir/three.bin", 0
s_missing: byte "$TMP/fs_ext_missing_999", 0
s_payload: byte "hello world!"
s_patch:   byte "WORLD!"

text_end:
align 0x1000
mem_end:
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/fs_runtime.asm" > "$TMP/rt_chk.out"
grep '# check summary:' "$TMP/rt_chk.out"

"$SAPPHIRE" build --target sysv_x64 "$TMP/fs_runtime.asm" -o "$TMP/rt_x64"
chmod +x "$TMP/rt_x64"
run_x64 "$TMP/rt_x64"
echo "PASS: sysv_x64 runtime suite passed (exit 0)."

"$SAPPHIRE" build --target aapcs64 "$TMP/fs_runtime.asm" -o "$TMP/rt_a64"
chmod +x "$TMP/rt_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	run_a64 "$TMP/rt_a64"
	echo "PASS: aapcs64 runtime suite passed (exit 0)."
else
	echo "SKIP: qemu-aarch64 not available for aapcs64 execution."
fi

echo "=== ALL STD/OS/FS EXTENDED CROSS-OS TESTS PASSED ==="
