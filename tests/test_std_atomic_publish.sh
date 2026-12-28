#!/usr/bin/env bash
# tests/test_std_atomic_publish.sh — Dual-Arch (sysv_x64 + aapcs64) verification of std/storage/atomic_publish
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"

TMP="$(mktemp -d /tmp/opencode/test_std_atomic_publish.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import Guarantee (sysv_x64 & aapcs64) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/storage/atomic_publish.asm" as ap
EOF
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: 0-byte import verified."

echo "=== 2. Standalone Pin-Safe Contract & Lint/Fmt Proof ==="
"$KY" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt std/storage/atomic_publish.asm

echo "=== 3. Dual-Arch Runtime Verification (publish <-> read_jailed, jail/symlink reject, WAL recovery, zlib R/W + bomb guard) ==="
cat > "$TMP/test_ap.hydro" <<'EOF'
import "std/storage/atomic_publish.asm" as ap

region text

export function run_tests(rfd: i64): i64
	if rfd < 0 then return 1 end

	local iw: ap.IntentWal
	if ap.open(&iw, rfd) ~= ap.OK then
		return 2
	end

	// 1. Atomic publish into nested subdir + jailed bounded read round-trip
	local payload: [16]u8
	for i in 0 ..< 16 do payload[i] = (0x41 + i) as u8 end
	if ap.publish_jailed_atomic(&iw, rfd, "sub/dir/hello.bin", &payload[0], 16, 1) ~= ap.OK then
		ap.close(&iw); return 3
	end

	local rbuf: [32]u8
	local nread, rst = ap.read_jailed_bounded(rfd, "sub/dir/hello.bin", &rbuf[0], 32)
	if rst ~= ap.OK or nread ~= 16 then
		ap.close(&iw); return 4
	end
	for i in 0 ..< 16 do
		if rbuf[i] ~= payload[i] then ap.close(&iw); return 5 end
	end

	// 2. Undersized buffer returns ERR_CAP (no silent truncation)
	local nshort, st_short = ap.read_jailed_bounded(rfd, "sub/dir/hello.bin", &rbuf[0], 8)
	if st_short ~= ap.ERR_CAP or nshort ~= 0 then
		ap.close(&iw); return 6
	end

	// 3. Traversal, absolute path, and symlink rejection on BOTH publish & read
	if ap.publish_jailed_atomic(&iw, rfd, "../escape.bin", &payload[0], 16, 2) == ap.OK then
		ap.close(&iw); return 7
	end
	if ap.publish_jailed_atomic(&iw, rfd, "/tmp/abs.bin", &payload[0], 16, 3) == ap.OK then
		ap.close(&iw); return 8
	end
	local _, st_esc = ap.read_jailed_bounded(rfd, "../escape.bin", &rbuf[0], 32)
	if st_esc == ap.OK then ap.close(&iw); return 9 end
	local _, st_sym_r = ap.read_jailed_bounded(rfd, "evil_link", &rbuf[0], 32)
	if st_sym_r == ap.OK then ap.close(&iw); return 10 end
	if ap.publish_jailed_atomic(&iw, rfd, "evil_link", &payload[0], 16, 4) == ap.OK then
		ap.close(&iw); return 11
	end

	// 4. WAL recovery: log an incomplete PREPARED intent, close, reopen -> incomplete_count == 1
	if ap.log(&iw, 1, 99, "pending.bin", 11) ~= ap.OK then
		ap.close(&iw); return 12
	end
	ap.close(&iw)
	local iw2: ap.IntentWal
	if ap.open(&iw2, rfd) ~= ap.OK then return 13 end
	if iw2.incomplete_count ~= 1 then ap.close(&iw2); return 14 end
	ap.close(&iw2)

	// 5. Bidirectional bounded zlib compress -> bomb-guarded inflate round-trip + bomb ratio reject (>4096 B)
	local raw: [8192]u8
	for i in 0 ..< 8192 do raw[i] = 0x5A end
	local zbuf: [8192]u8
	local zlen, zst = ap.zlib_compress_bounded(&raw[0], 8192, &zbuf[0], 8192)
	if zst ~= ap.OK or zlen == 0 or zlen >= 1024 then return 15 end

	local out: [8192]u8
	local dlen, dst = ap.bomb_guard_zlib_inflate(&zbuf[0], zlen, &out[0], 8192, 1024)
	if dst ~= ap.OK or dlen ~= 8192 then return 16 end
	for i in 0 ..< 8192 do
		if out[i] ~= 0x5A then return 17 end
	end

	// Max ratio 2 must reject 8192B / ~40B compression bomb with ERR_CAP!
	local _, b_st = ap.bomb_guard_zlib_inflate(&zbuf[0], zlen, &out[0], 8192, 2)
	if b_st ~= ap.ERR_CAP then return 18 end

	return 0
end

end
EOF

"$HYDRO" compile -t portable "$TMP/test_ap.hydro" -o "$TMP/test_ap.asm"

cat > "$TMP/harness.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as sys
import "std/mem.hydro" as mem
import "std/hash/crc32c.hydro" as crc32c
import "std/os/linux.asm" as linux
import "std/os/fs.asm" as os_fs
import "std/os/vm.asm" as vm
import "std/storage/wal.asm" as wal
import "std/compress/deflate.hydro" as def
import "std/storage/atomic_publish.asm" as ap
import "$TMP/test_ap.asm" as tv

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
		movi @a0, sys.AT_FDCWD
		addr @a1, s_dot
		movi @a2, sys.O_RDONLY | sys.O_DIRECTORY | sys.O_CLOEXEC
		a3 = 0
		invoke linux.openat
		a0 := r0
		invoke tv.run_tests
		a0 := r0
		if_arch x86
			mov eax, 60
			syscall
		elseif_arch aarch64
			mov x8, #93
			svc #0
		end
	end

emit mem.text
emit_once crc32c.text
emit linux.text
emit os_fs.text
emit vm.text
emit wal.text
emit def.text
emit ap.text
emit tv.text

s_dot: byte ".", 0
emit_once crc32c.rodata
emit def.rodata
emit ap.rodata
emit tv.rodata

align 4096
text_end:
mem_end = text_end + 0x1000
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/harness.asm"
"$KY" build --target sysv_x64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_x64"
"$KY" build --target aapcs64 --prune --opt max "$TMP/harness.asm" -o "$TMP/t_a64"
chmod +x "$TMP/t_x64" "$TMP/t_a64"

for arch in x64 a64; do
	WS="$TMP/ws_${arch}"
	mkdir -p "$WS"
	ln -s /etc/hostname "$WS/evil_link"
	(cd "$WS" && if [ "$arch" = "x64" ]; then run_x64 "$TMP/t_x64"; else run_a64 "$TMP/t_a64"; fi)
done
echo "PASS: test_std_atomic_publish (sysv_x64 & aapcs64)"
