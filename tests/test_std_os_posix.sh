#!/usr/bin/env bash
# tests/test_std_os_posix.sh — Dual-Arch (sysv_x64 + aapcs64) verification of POSIX OS primitives
# Covers: std/os/{fs,proc,vm}.asm — getpid/getuid/geteuid/getgid/getegid/get_ids, sigpipe_set,
#         getrusage, rlimit_op, open_excl_temp, flock, ioctl, mmap_raw, munmap_raw.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_os_posix.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee (Linux & Darwin, x86-64 & AArch64) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/os/fs.asm" as os_fs
import "std/os/proc.asm" as os_proc
import "std/os/vm.asm" as os_vm
EOF
for tgt in sysv_x64 aapcs64 darwin_x64 darwin_a64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified across Linux & Darwin (x86-64 & AArch64)."

echo "=== 2. Standalone Pin-Safe Contract, Lint & Fmt Proofs ==="
for f in std/os/linux_fs.asm std/os/linux_proc.asm std/os/proc.asm std/os/vm.asm; do
	"$KY" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt "$f"
done
for f in std/os/darwin_fs.asm std/os/darwin_proc.asm std/os/proc.asm std/os/vm.asm; do
	"$KY" check --target darwin_x64,darwin_a64 --check-unemitted --std-pin --pin-safe --lint --fmt "$f"
done
"$KY" check --target aapcs64,darwin_a64 --check-unemitted --std-pin --pin-safe --lint --fmt std/os/fs.asm
echo "PASS: All contracts, pin-safety, lint, and fmt checks passed."

echo "=== 3. Dual-Arch Runtime Verification (sysv_x64 & aapcs64) ==="
TMP_FILE="$TMP/excl_test_file"
cat > "$TMP/test_posix.hydro" <<EOF
import "std/os/fs.asm" as os_fs
import "std/os/proc.asm" as os_proc
import "std/os/vm.asm" as os_vm

region text

export function run_tests(tmp_path: *const u8): i64
	// 1. Identity getters & get_ids
	local pid: i64 = os_proc.getpid()
	if pid <= 0 then return 1 end
	local ppid: i64 = os_proc.getppid() as i64
	if ppid <= 0 then return 2 end
	local uid: i64 = os_proc.getuid()
	local euid: i64 = os_proc.geteuid()
	local gid: i64 = os_proc.getgid()
	local egid: i64 = os_proc.getegid()
	if uid < 0 or euid < 0 or gid < 0 or egid < 0 then return 3 end

	local ids: [5]u64
	if os_proc.get_ids(&ids[0]) ~= 0 then return 4 end
	if (ids[0] as i64) ~= uid then return 5 end
	if (ids[1] as i64) ~= euid then return 6 end
	if (ids[2] as i64) ~= gid then return 7 end
	if (ids[3] as i64) ~= egid then return 8 end
	if (ids[4] as i64) ~= ppid then return 9 end

	// 2. sigpipe_set (SIG_IGN then SIG_DFL)
	if os_proc.sigpipe_set(1) ~= 0 then return 10 end
	if os_proc.sigpipe_set(0) ~= 0 then return 11 end

	// 3. getrusage (RUSAGE_SELF=0 + invalid who -> -EINVAL)
	local ru_buf: [144]u8
	if os_proc.getrusage(0, &ru_buf[0]) ~= 0 then return 12 end
	if os_proc.getrusage(999, &ru_buf[0]) ~= -22 then return 13 end

	// 4. rlimit_op (RLIMIT_NOFILE=7 get + set back + invalid resource -> -EINVAL)
	local lim: [2]u64
	if os_proc.rlimit_op(7, 0, &lim[0]) ~= 0 then return 14 end
	if lim[0] == 0 or lim[0] > lim[1] then return 15 end
	if os_proc.rlimit_op(7, 1, &lim[0]) ~= 0 then return 16 end
	if os_proc.rlimit_op(999, 0, &lim[0]) ~= -22 then return 17 end

	// 5. open_excl_temp + O_EXCL collision + flock + ioctl
	local fd: i64 = os_fs.open_excl_temp(tmp_path)
	if fd < 3 then return 18 end
	local fd2: i64 = os_fs.open_excl_temp(tmp_path)
	if fd2 ~= -17 then return 19 end // -EEXIST

	if os_fs.flock(fd, (os_fs.LOCK_EX | os_fs.LOCK_NB) as u32) ~= 0 then return 20 end
	if os_fs.flock(fd, os_fs.LOCK_UN as u32) ~= 0 then return 21 end

	// TIOCGWINSZ (0x5413) on regular file -> -ENOTTY (-25); on fd=-1 -> -EBADF (-9)
	local ws: [8]u8
	if os_fs.ioctl(fd, 0x5413, (&ws[0]) as u64) ~= -25 then return 22 end
	if os_fs.ioctl(-1, 0x5413, (&ws[0]) as u64) ~= -9 then return 23 end

	if os_fs.close(fd) ~= 0 then return 24 end
	if os_fs.unlink(tmp_path) ~= 0 then return 25 end

	// 6. mmap_raw / munmap_raw (anonymous RW + invalid length=0 -> -EINVAL)
	local req: [5]u64
	req[0] = 4096      // length
	req[1] = 3         // PROT_READ | PROT_WRITE
	req[2] = 0x22      // MAP_PRIVATE | MAP_ANONYMOUS
	req[3] = (-1) as u64
	req[4] = 0         // offset
	local mapped: i64 = os_vm.mmap_raw(&req[0])
	if mapped <= 0 then return 26 end
	local p64: *u64 = mapped as *u64
	p64[0] = 0xDEADBEEF12345678
	if p64[0] ~= 0xDEADBEEF12345678 then return 27 end
	if os_vm.munmap_raw(mapped as u64, 4096) ~= 0 then return 28 end

	req[0] = 0
	if os_vm.mmap_raw(&req[0]) ~= -22 then return 29 end // -EINVAL

	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/test_posix.hydro" -o "$TMP/test_posix.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/fs.asm" as os_fs
import "std/os/proc.asm" as os_proc
import "std/os/vm.asm" as os_vm
import "$TMP/test_posix.asm" as tp

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		addr @a0, _tmp_path
		invoke tp.run_tests
		a0 := r0
		if_arch x86
			mov eax, 60
			syscall
		elseif_arch aarch64
			mov x8, #93
			svc #0
		end
	end

emit os_fs.text
emit os_proc.text
emit os_vm.text
emit tp.text

align 8
_tmp_path:
	byte "$TMP_FILE", 0

align 4096
text_end:
mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/harness.asm"
"$KY" build --target sysv_x64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_x64"
chmod +x "$TMP/t_x64"
run_x64 "$TMP/t_x64"
"$KY" build --target aapcs64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_a64"
chmod +x "$TMP/t_a64"
run_a64 "$TMP/t_a64"
echo "PASS: test_std_os_posix (sysv_x64 & aapcs64)"
