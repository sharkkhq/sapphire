#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
	HOST_ABI="aapcs64"
else
	HOST_ABI="sysv_x64"
fi

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_groudon_exe.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cd "$ROOT"

echo "=== 1. Self-host peak RSS check (< 128 MiB on sysv_x64 & aapcs64) ==="
python3 - "$KY" "$TMP" <<'PYEOF'
import os, sys
ky, tmp = sys.argv[1], sys.argv[2]
limit_kib = 128 * 1024
for tgt in ("sysv_x64", "aapcs64"):
    out_path = os.path.join(tmp, f"sapphire_{tgt}.bin")
    pid = os.fork()
    if pid == 0:
        os.execv(ky, [ky, "build", "--target", tgt, "src/sapphire.asm", "-o", out_path])
    _, status, ru = os.wait4(pid, 0)
    rc = os.waitstatus_to_exitcode(status)
    if rc != 0:
        sys.stderr.write(f"FAIL: {ky} build --target {tgt} src/sapphire.asm exited {rc}\n")
        sys.exit(1)
    mib = ru.ru_maxrss / 1024.0
    print(f"  {tgt}: peak RSS = {mib:.2f} MiB ({ru.ru_maxrss} KiB) [limit < 128.00 MiB]")
    if ru.ru_maxrss >= limit_kib:
        sys.stderr.write(f"FAIL: {tgt} peak RSS {mib:.2f} MiB >= 128 MiB\n")
        sys.exit(1)
PYEOF
echo "PASS: self-host peak RSS is well under 128 MiB on both sysv_x64 and aapcs64."

echo "=== 2. Build native std/exe.asm validator binary ($HOST_ABI) ==="
cat > "$TMP/exe_validator.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/abi/exe.asm" as exe
import "std/hash/crc32c.asm" as crc
import "std/exe.asm" as exefmt

org 0x400000

ehdr:
	emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit crc.rodata
emit crc.text
emit exefmt.text

contract sys_exit_group
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

sys_exit_group:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

// CLI: exe_validator <file.exe> <expected_arch:1=x64|2=arm64>
// Verifies EXE_OK, EXE_KIND_USER, EXE_F_PIC set, EXE_F_FIXED clear, image_base==0,
// 0 RWX segments, valid entry_rva inside SEG_RX, and valid ISA0 + DBG0 extensions.
// Exits 0 on pass; non-zero error code on failure.
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3

		if_arch x86
			mov @sv0, rsp
		elseif_arch aarch64
			mov @sv0, sp
		end

		frame locals(pol: exefmt.ExePolicy, info: exefmt.ExeInfo), align 16
			t0 = mem64[sv0]
			if t0 <u 3 then
				a0 = 90
				invoke sys_exit_group
			end

			t0 = 0
			mem64[stack + frame.pol + 0] = t0
			mem64[stack + frame.pol + 8] = t0

			// argv[2] = expected_arch ('1' or '2')
			a0 = mem64[sv0 + 24]
			t0 = mem8[a0]
			t0 -= '0'
			mem8[stack + frame.pol + exefmt.ExePolicy.expected_arch] = t0
			t0 = exe.EXE_KIND_USER
			mem8[stack + frame.pol + exefmt.ExePolicy.expected_kind] = t0
			t0 = 12
			mem8[stack + frame.pol + exefmt.ExePolicy.host_page_shift] = t0
			t0:32 = exefmt.EXE_VAL_F_ALL
			mem32[stack + frame.pol + exefmt.ExePolicy.flags] = t0:32
			t0 = -1
			mem64[stack + frame.pol + exefmt.ExePolicy.host_isa_mask] = t0

			// Open argv[1]
			movi @a0, sys.AT_FDCWD
			a1 = mem64[sv0 + 16]
			a2 = sys.O_RDONLY
			if_arch x86
				xor r10d, r10d
				sys_trap sys.SYS_OPENAT
			elseif_arch aarch64
				mov @a3, 0
				sys_trap sys.SYS_OPENAT
			end
			if r0 <s 0 then
				a0 = 91
				invoke sys_exit_group
			end
			sv1 = r0
			sv2 = 0
			movi @sv3, rw_in
			movi @a3, 2097152
			while sv2 <u a3 do
				a0 = sv1
				a1 = sv3
				a1 += sv2
				a2 = a3
				a2 -= sv2
				sys_trap sys.SYS_READ
				if r0 <=s 0 then
					break
				end
				sv2 += r0
			end
			a0 = sv1
			sys_trap sys.SYS_CLOSE

			if sv2 == 0 then
				a0 = 92
				invoke sys_exit_group
			end

			a0 = sv3
			a1 = sv2
			addr_stack @a2, frame.pol
			addr_stack @a3, frame.info
			invoke exefmt.validate
			if r0 ~= exe.EXE_OK then
				a0 = 100
				a0 -= r0
				invoke sys_exit_group
			end

			// Enforce EXE_KIND_USER
			t0 = mem8[stack + frame.info + exefmt.ExeInfo.kind]
			if t0 ~= exe.EXE_KIND_USER then
				a0 = 11
				invoke sys_exit_group
			end

			// Enforce EXE_F_PIC set and EXE_F_FIXED clear
			t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.flags]
			t1:32 = t0:32
			t1:32 &= exe.EXE_F_PIC
			if t1:32 == 0 then
				a0 = 12
				invoke sys_exit_group
			end
			t1:32 = t0:32
			t1:32 &= exe.EXE_F_FIXED
			if t1:32 ~= 0 then
				a0 = 13
				invoke sys_exit_group
			end

			// Enforce PIC image_base == 0
			t0 = mem64[stack + frame.info + exefmt.ExeInfo.image_base]
			if t0 ~= 0 then
				a0 = 14
				invoke sys_exit_group
			end

			// Enforce entry_seg_idx valid and points to SEG_RX
			t0 = mem8[stack + frame.info + exefmt.ExeInfo.entry_seg_idx]
			t1 = mem8[stack + frame.info + exefmt.ExeInfo.seg_count]
			if t0 >=u t1 then
				a0 = 15
				invoke sys_exit_group
			end
			a0 = sv3
			a1 = t0
			invoke exefmt.segment
			t0 = mem8[r0 + exe.ExeSegment.kind]
			if t0 ~= exe.SEG_RX then
				a0 = 16
				invoke sys_exit_group
			end

			// Enforce ISA0 & DBG0 present
			t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.isa0_off]
			t1:32 = mem32[stack + frame.info + exefmt.ExeInfo.isa0_size]
			if t0:32 == 0 then
				a0 = 17
				invoke sys_exit_group
			end
			if t1:32 == 0 then
				a0 = 18
				invoke sys_exit_group
			end
			t0:32 = mem32[stack + frame.info + exefmt.ExeInfo.dbg0_off]
			t1:32 = mem32[stack + frame.info + exefmt.ExeInfo.dbg0_size]
			if t0:32 == 0 then
				a0 = 19
				invoke sys_exit_group
			end
			if t1:32 == 0 then
				a0 = 20
				invoke sys_exit_group
			end

			a0 = 0
			invoke sys_exit_group
		end
	end

align 4096
text_end:
rw_in = text_end
mem_end = text_end + 2097152
EOF
"$KY" build --target "$HOST_ABI" "$TMP/exe_validator.asm" -o "$TMP/exe_validator"
chmod +x "$TMP/exe_validator"
echo "PASS: built std/exe.asm validator binary."

echo "=== 3. Build & validate all 4 Groudon EXE1 images (sapphire & hydro x sysv_x64 & aapcs64) ==="
"$KY" build --target sysv_x64 --emit exe src/sapphire_exe.asm -o "$TMP/sapphire_x64.exe"
"$KY" build --target aapcs64  --emit exe src/sapphire_exe.asm -o "$TMP/sapphire_a64.exe"
"$KY" build --target sysv_x64 --emit exe tools/hydro/hydro_exe.asm -o "$TMP/hydro_x64.exe"
"$KY" build --target aapcs64  --emit exe tools/hydro/hydro_exe.asm -o "$TMP/hydro_a64.exe"

"$TMP/exe_validator" "$TMP/sapphire_x64.exe" 1
"$TMP/exe_validator" "$TMP/sapphire_a64.exe" 2
"$TMP/exe_validator" "$TMP/hydro_x64.exe" 1
"$TMP/exe_validator" "$TMP/hydro_a64.exe" 2
echo "PASS: all 4 EXE1 images validated (EXE1 magic, CRC32C, USER, PIC, 0-RWX, entry in SEG_RX, ISA0, DBG0)."

echo "=== 4. Contract verification on src/sapphire_exe.asm & tools/hydro/hydro_exe.asm ==="
for src_f in src/sapphire_exe.asm tools/hydro/hydro_exe.asm; do
	for tgt in sysv_x64 aapcs64; do
		OUT=$("$KY" check --target "$tgt" --emit exe --contracts "$src_f" 2>&1)
		if ! printf '%s\n' "$OUT" | grep -q '0 violated, 0 unproven, 0 findings'; then
			printf '%s\n' "$OUT"
			echo "FAIL: contracts failed for $src_f ($tgt)"
			exit 1
		fi
		SUMMARY=$(printf '%s\n' "$OUT" | grep 'check summary:' | tail -n 1)
		echo "  PASS: $src_f ($tgt) -> $SUMMARY"
	done
done
echo "PASS: all Groudon EXE1 tests passed."
