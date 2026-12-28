#!/usr/bin/env bash
# 6-ABI verification suite for std/storage/wal.asm and std/storage/kkv.asm (Issue #138)
# Verifies:
#   1. Zero-byte-on-import across all 6 targets (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64)
#   2. Zero abi.s5 / r15 / x28 pin-safety gate
#   3. Strict direct --contracts --lint --fmt --pin-safe --no-simd on wal.asm & kkv.asm across all 6 targets
#   4. Combined 6-ABI emitted pin-safe contract proof across all 6 targets
#   5. Hydro FFI check (./hydro check) exercising all public wal.* and kkv.* functions
#   6. Dual-arch (sysv_x64 & aapcs64) runtime test using <= 4-arg APIs (open_cfg, read_record, read_into)
#      with crash-recovery, put/get/delete/compact, and byte-identical .wal/.kkv file verification.
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"

TMP="$(mktemp -d /tmp/opencode/test_std_storage_6abi.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL6="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"

echo "=== 1. Zero-Byte-On-Import Guarantee (All 6 Targets) ==="
cat > "$TMP/imp_wal.asm" <<'EOF'
import "std/storage/wal.asm" as wal
EOF
cat > "$TMP/imp_kkv.asm" <<'EOF'
import "std/storage/kkv.asm" as kkv
EOF

for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/imp_wal.asm" -o "$TMP/imp_wal_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_wal_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: wal.asm import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: wal.asm emits 0 bytes on import across all 6 targets."

for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/imp_kkv.asm" -o "$TMP/imp_kkv_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_kkv_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: kkv.asm import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: kkv.asm emits 0 bytes on import across all 6 targets."

echo "=== 2. Pin-Safety Gate (Zero abi.s5 / r15 / x28 in wal.asm & kkv.asm) ==="
python3 - "$ROOT" <<'PY'
import os, re, sys
root = sys.argv[1]
pat = re.compile(r'\b(abi\.s5|r15[dwb]?|[xw]28)\b')
for rel in ("std/storage/wal.asm", "std/storage/kkv.asm"):
    p = os.path.join(root, rel)
    for i, line in enumerate(open(p), 1):
        code = line.split("//")[0]
        if pat.search(code):
            print(f"FAIL: {rel}:{i}: {code.strip()}")
            sys.exit(1)
PY
echo "PASS: 0 occurrences of abi.s5 / r15 / x28 in wal.asm & kkv.asm."

echo "=== 3. Direct 6-ABI --contracts --lint --fmt --pin-safe --no-simd ==="
for mod in std/storage/wal.asm std/storage/kkv.asm; do
	out=$("$SAPPHIRE" check --target "$ALL6" --no-simd --contracts --lint --fmt --pin-safe "$ROOT/$mod" 2>&1)
	if printf '%s\n' "$out" | grep -qE '([1-9][0-9]* violated|[1-9][0-9]* unproven|[1-9][0-9]* findings|error:)'; then
		echo "FAIL: direct 6-ABI check failed for $mod"
		printf '%s\n' "$out"
		exit 1
	fi
	echo "PASS: direct 6-ABI check clean for $mod"
done

echo "=== 4. Combined 6-ABI Emitted Pin-Safe Contract Proof ==="
cat > "$TMP/storage_6abi.asm" <<'EOF'
import "std/os/fs.asm" as osfs
import "std/hash/crc32c.hydro" as crc32c
import "std/ds/hashmap.hydro" as hm
import "std/compress/lz4.hydro" as lz4
import "std/storage/wal.asm" as wal
import "std/storage/kkv.asm" as kkv

org 0x400000
emit crc32c.rodata
emit crc32c.text
emit osfs.text
emit hm.text
emit lz4.text
emit wal.text
emit kkv.text
if_abi win64
	emit osfs.iat
	emit osfs.idt
	emit osfs.rdata
end
EOF

"$SAPPHIRE" check --target "$ALL6" --no-simd --contracts --pin-safe "$TMP/storage_6abi.asm" > "$TMP/pin_all6.out" 2>&1
grep -E '^(# target:|# check summary:)' "$TMP/pin_all6.out"
if grep -qE '([1-9][0-9]* violated|[1-9][0-9]* unproven|[1-9][0-9]* findings)' "$TMP/pin_all6.out"; then
	cat "$TMP/pin_all6.out"
	echo "FAIL: 6-ABI pin-safe contract proof had violations/unproven/findings"
	exit 1
fi
echo "PASS: Combined 6-ABI pin-safe contract proof passed (0 violated, 0 unproven, 0 findings)."

echo "=== 5. Hydro FFI Verification (./hydro check) ==="
cat > "$TMP/check_storage.hydro" <<'EOF'
import "std/storage/wal.asm" as wal
import "std/storage/kkv.asm" as kkv

region text
	export function exercise_storage(w: *wal.Wal, db: *kkv.Kkv, path: *const u8, cfg: *const kkv.KkvOpenConfig, rr: *wal.WalReadResult, buf: *u8): i64
		local r1: isize = wal.open(w, path)
		local r2: isize = wal.append(w, 1 as u32, buf as *const u8, 4 as usize)
		local r3: i32 = wal.sync(w)
		local r4: isize = wal.read_into(w, 0 as u64, rr)
		local n5: isize, next5: u64 = wal.read_record(w, 0 as u64, buf, 64 as usize)
		local r6: isize = wal.recover(w, buf, 64 as usize)
		local r7: i32 = wal.close(w)
		local k1: isize = kkv.open_cfg(db, path, cfg)
		local k2: isize = kkv.put(db, 42 as u64, buf as *const u8, 4 as usize)
		local g_len: usize, g_ok: bool = kkv.get(db, 42 as u64, buf, 64 as usize)
		local k3: isize = kkv.remove(db, 42 as u64)
		local k4: i32 = kkv.sync(db)
		local k5: isize = kkv.compact(db, path, path)
		local k6: i32 = kkv.close(db)
		return (r1 as i64) + (r2 as i64) + (r3 as i64) + (r4 as i64) + (n5 as i64) + (next5 as i64) + (r6 as i64) + (r7 as i64) + (k1 as i64) + (k2 as i64) + (g_len as i64) + (g_ok as i64) + (k3 as i64) + (k4 as i64) + (k5 as i64) + (k6 as i64)
	end
end
EOF

HYDRO_OUT="$("$HYDRO" check "$TMP/check_storage.hydro" 2>&1)"
echo "hydro check: $HYDRO_OUT"
if ! printf '%s\n' "$HYDRO_OUT" | grep -q 'ok'; then
	echo "FAIL: ./hydro check did not report ok"
	exit 1
fi
echo "PASS: ./hydro check importing std/storage/wal.asm & std/storage/kkv.asm -> ok."

echo "=== 6. Dual-Arch Runtime Test (<= 4-arg APIs + Byte-Identical .wal/.kkv Check) ==="
cat > "$TMP/storage_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/fs.asm" as osfs
import "std/hash/crc32c.hydro" as crc32c
import "std/compress/lz4.hydro" as lz4
import "std/ds/hashmap.hydro" as hm
import "std/storage/wal.asm" as wal
import "std/storage/kkv.asm" as kkv

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit crc32c.rodata
emit crc32c.text
emit osfs.text
emit lz4.text
emit hm.text
emit wal.text
emit kkv.text

contract sys_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

contract _start
	inputs    none
	outputs   none
	clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
	stack_max 1024
	noreturn
end

align 16
sys_exit:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
		let p_wal @ abi.s0, p_db @ abi.s1, off0 @ abi.s2, off1 @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(rr: u8[40], cfg: u8[32]), align 16
			// ---- WAL <= 4-arg lifecycle (open, append, read_record, read_into, recover, close) ----
			addr.near @p_wal, g_wal
			a0 = p_wal
			addr.near @a1, s_wal_path
			invoke wal.open
			if r0 ~= 0 then
				a0 = 1
				invoke sys_exit
			end

			a0 = p_wal
			a1 = 11
			addr.near @a2, s_v1
			a3 = 10
			invoke wal.append
			if r0 ~= 0 then
				a0 = 2
				invoke sys_exit
			end
			off0 = r0

			a0 = p_wal
			a1 = 22
			addr.near @a2, s_v2
			a3 = 12
			invoke wal.append
			if r0 ~= 26 then
				a0 = 3
				invoke sys_exit
			end
			off1 = r0

			a0 = p_wal
			invoke wal.sync
			if r0 ~= 0 then
				a0 = 4
				invoke sys_exit
			end

			// 4-arg wal.read_record on record 0 -> (10, 26)
			a0 = p_wal
			a1 = off0
			addr.near @a2, g_read_buf
			a3 = 256
			invoke wal.read_record
			if r0 ~= 10 then
				a0 = 5
				invoke sys_exit
			end
			if r1 ~= 26 then
				a0 = 6
				invoke sys_exit
			end

			// 3-arg wal.read_into on record 1 -> 12, flags == 22, next_off == 54
			addr.near @t0, g_read_buf
			mem64[stack + frame.rr + wal.WalReadResult.dst] = t0
			t0 = 256
			mem64[stack + frame.rr + wal.WalReadResult.dst_cap] = t0
			a0 = p_wal
			a1 = off1
			addr_stack @a2, frame.rr
			invoke wal.read_into
			if r0 ~= 12 then
				a0 = 7
				invoke sys_exit
			end
			t0 = mem32[stack + frame.rr + wal.WalReadResult.hdr + wal.WalRecHdr.flags]
			if t0 ~= 22 then
				a0 = 8
				invoke sys_exit
			end
			t0 = mem64[stack + frame.rr + wal.WalReadResult.next_off]
			if t0 ~= 54 then
				a0 = 9
				invoke sys_exit
			end

			// Append corrupt tail, recover, verify truncation
			a0 = mem64[p_wal + wal.Wal.fd]
			addr.near @a1, s_corrupt
			a2 = 9
			a3 = 54
			invoke osfs.pwrite
			if r0 ~= 9 then
				a0 = 10
				invoke sys_exit
			end

			a0 = p_wal
			addr.near @a1, g_scratch
			a2 = 1024
			invoke wal.recover
			if r0 ~= 2 then
				a0 = 11
				invoke sys_exit
			end
			t0 = mem64[p_wal + wal.Wal.truncated_tail]
			if t0 ~= 1 then
				a0 = 12
				invoke sys_exit
			end

			a0 = p_wal
			invoke wal.close
			if r0 ~= 0 then
				a0 = 13
				invoke sys_exit
			end

			// ---- KKV <= 4-arg lifecycle (open_cfg, put, get, remove, compact, reopen via open_cfg) ----
			addr.near @p_db, g_kkv
			addr.near @t0, g_hm_entries
			mem64[stack + frame.cfg + kkv.KkvOpenConfig.entries] = t0
			t0 = 64
			mem64[stack + frame.cfg + kkv.KkvOpenConfig.capacity] = t0
			addr.near @t0, g_scratch
			mem64[stack + frame.cfg + kkv.KkvOpenConfig.scratch] = t0
			movi @t0, 8192
			mem64[stack + frame.cfg + kkv.KkvOpenConfig.scratch_cap] = t0

			a0 = p_db
			addr.near @a1, s_kkv_path
			addr_stack @a2, frame.cfg
			invoke kkv.open_cfg
			if r0 ~= 0 then
				a0 = 20
				invoke sys_exit
			end

			a0 = p_db
			addr.near @a1, g_lz4_scratch
			invoke kkv.set_lz4_scratch

			a0 = p_db
			a1 = 100
			addr.near @a2, s_v1
			a3 = 10
			invoke kkv.put
			if r0 ~= 0 then
				a0 = 21
				invoke sys_exit
			end

			a0 = p_db
			a1 = 200
			addr.near @a2, s_v2
			a3 = 12
			invoke kkv.put
			if r0 ~= 0 then
				a0 = 22
				invoke sys_exit
			end

			// Delete key 200
			a0 = p_db
			a1 = 200
			invoke kkv.remove
			if r0 ~= 0 then
				a0 = 23
				invoke sys_exit
			end

			// Compact
			a0 = p_db
			addr.near @a1, s_kkv_tmp
			addr.near @a2, s_kkv_path
			invoke kkv.compact
			if r0 ~= 1 then
				a0 = 24
				invoke sys_exit
			end

			a0 = p_db
			invoke kkv.close
			if r0 ~= 0 then
				a0 = 25
				invoke sys_exit
			end

			// Reopen with open_cfg and verify key 100 intact, key 200 gone
			a0 = p_db
			addr.near @a1, s_kkv_path
			addr_stack @a2, frame.cfg
			invoke kkv.open_cfg
			if r0 ~= 1 then
				a0 = 26
				invoke sys_exit
			end

			a0 = p_db
			a1 = 100
			addr.near @a2, g_read_buf
			a3 = 256
			invoke kkv.get
			if r1 ~= 1 then
				a0 = 27
				invoke sys_exit
			end
			if r0 ~= 10 then
				a0 = 28
				invoke sys_exit
			end

			a0 = p_db
			a1 = 200
			addr.near @a2, g_read_buf
			a3 = 256
			invoke kkv.get
			if r1 ~= 0 then
				a0 = 29
				invoke sys_exit
			end

			a0 = p_db
			invoke kkv.close
			if r0 ~= 0 then
				a0 = 30
				invoke sys_exit
			end

			a0 = 0
			invoke sys_exit
		end
	end

s_wal_path: byte "check.wal", 0
s_kkv_path: byte "check.kkv", 0
s_kkv_tmp:  byte "check.kkv.tmp", 0
s_v1:       byte "alpha-0123"
s_v2:       byte "beta-4567890"
s_corrupt:  byte 0x57, 0x41, 0x4C, 0x31, 0x00, 0x00, 0x00, 0x00, 0xFF

align 0x1000
text_end:

region bss, nobits, align=16
g_wal:         reserve u8[wal.Wal.SIZE]
g_kkv:         reserve u8[kkv.Kkv.SIZE]
g_hm_entries:  reserve u8[64 * hm.HmEntry.SIZE]
g_lz4_scratch: reserve u8[lz4.LZ4_SCRATCH_BYTES]
g_scratch:     reserve u8[8192]
g_read_buf:    reserve u8[256]
end
emit bss
mem_end:
EOF

"$SAPPHIRE" build --target aapcs64 "$TMP/storage_rt.asm" -o "$TMP/rt_a64"
"$SAPPHIRE" build --target sysv_x64 "$TMP/storage_rt.asm" -o "$TMP/rt_x64"
chmod +x "$TMP/rt_a64" "$TMP/rt_x64"

mkdir -p "$TMP/run_a64" "$TMP/run_x64"
(cd "$TMP/run_a64" && run_a64 "$TMP/rt_a64")
(cd "$TMP/run_x64" && run_x64 "$TMP/rt_x64")

cmp "$TMP/run_a64/check.wal" "$TMP/run_x64/check.wal"
cmp "$TMP/run_a64/check.kkv" "$TMP/run_x64/check.kkv"
echo "PASS: Dual-arch <= 4-arg runtime tests passed AND .wal / .kkv files are byte-identical!"

echo "=== ALL 6-ABI STORAGE TESTS PASSED ==="
