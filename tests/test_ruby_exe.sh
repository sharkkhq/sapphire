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
TMP="$(mktemp -d "$TMP_BASE/test_ruby_exe.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

cd "$ROOT"

echo "=== 1. Self-host peak RSS check (< 320 MiB on sysv_x64 & aapcs64) ==="
python3 - "$KY" "$TMP" <<'PYEOF'
import os, sys
ky, tmp = sys.argv[1], sys.argv[2]
# Raised from 128 MiB -> 320 MiB after src/ grew from 181K -> 260K LOC (+prove/opt/serve/fix/macho/coff,
# 8 GPU *_v2/CPU SIMD imports, Stmt.SIZE 128 -> 136); current peak is ~240 MiB (x64) / ~225 MiB (a64).
limit_kib = 320 * 1024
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
    print(f"  {tgt}: peak RSS = {mib:.2f} MiB ({ru.ru_maxrss} KiB) [limit < 320.00 MiB]")
    if ru.ru_maxrss >= limit_kib:
        sys.stderr.write(f"FAIL: {tgt} peak RSS {mib:.2f} MiB >= 320 MiB\n")
        sys.exit(1)
PYEOF
echo "PASS: self-host peak RSS is well under 320 MiB on both sysv_x64 and aapcs64."

echo "=== 2. Build native std/exe/exe.hydro validator binary ($HOST_ABI) ==="
cat > "$TMP/exe_validator.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/abi/exe.asm" as exe
import "std/hash/crc32c.hydro" as crc
import "std/exe/exe.hydro" as exefmt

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
			movi @a3, 16777216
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
mem_end = text_end + 16777216
EOF
"$KY" build --target "$HOST_ABI" "$TMP/exe_validator.asm" -o "$TMP/exe_validator"
chmod +x "$TMP/exe_validator"
echo "PASS: built std/exe/exe.hydro validator binary."

echo "=== 3. Build & validate all 4 Ruby EXE1 images (sapphire & hydro x sysv_x64 & aapcs64) ==="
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
		OUT=$("$KY" check --target "$tgt" --emit exe --contracts --failures-only -H direct-match-dispatch "$src_f" 2>&1)
		if ! printf '%s\n' "$OUT" | grep -q '0 violated, 0 unproven, 0 findings'; then
			printf '%s\n' "$OUT"
			echo "FAIL: contracts failed for $src_f ($tgt)"
			exit 1
		fi
		SUMMARY=$(printf '%s\n' "$OUT" | grep 'check summary:' | tail -n 1)
		echo "  PASS: $src_f ($tgt) -> $SUMMARY"
	done
done

echo "=== 5. Dual-arch runtime slab-expansion test for os_ruby.asm & sys.asm alloc (#96) ==="
sed -n '/^alloc:/,/^\.s_oom:/p' src/os_ruby.asm > "$TMP/ruby_alloc.asm"
sed -n '/^alloc:/,/^\.s_oom:/p' src/sys.asm > "$TMP/sys_alloc.asm"

for variant in ruby_alloc sys_alloc; do
	# Strip `sapphire.` / `st.` constant qualifiers inside extracted alloc so it binds to the harness's constants
	sed -E 's/(sapphire|st)\.//g' "$TMP/${variant}.asm" > "$TMP/${variant}_inline.asm"
	{
		cat <<'EOF'
pin state @ sysv_x64:r15, aapcs64:x28

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as linux

org 0x400000

ehdr:
	emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

ST_ARENA_CUR   = 0
ST_ARENA_END   = 8
ST_SLAB_HEAD   = 16
SLAB_HDR_SIZE  = 24
ARENA_SLAB_MIN = 1048576

contract exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

exit:
	do
		sys_trap linux.SYS_EXIT_GROUP
	end

contract write_cstr
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  flags
	stack_max 0
	stack_net 0
end

write_cstr:
	do
		ret
	end

contract mmap_anon
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

mmap_anon:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		a1 := a0
		a0 = 0
		a2 = linux.PROT_READ | linux.PROT_WRITE
		a3 = linux.MAP_PRIVATE | linux.MAP_ANONYMOUS
		a4 = -1
		a5 = 0
		if_arch x86
			mov r10, @a3
			sys_trap linux.SYS_MMAP
		elseif_arch aarch64
			sys_trap linux.SYS_MMAP
		end
		ret
	end

align 4
EOF
		cat "$TMP/${variant}_inline.asm"
		cat <<'EOF'

align 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_base @ abi.s0, s_p1 @ abi.s1, s_cur1 @ abi.s2, s_end1 @ abi.s3, s_p2 @ abi.s4

		// Pin state to rw_state and seed a tiny 256-byte initial arena
		movi @t0, rw_state
		if_arch x86
			mov r15, @t0		// advise:ignore pin-clobber
		elseif_arch aarch64
			mov x28, @t0		// advise:ignore pin-clobber
		end
		movi @s_base, rw_init_arena
		mem64[state + ST_ARENA_CUR] = s_base
		t0 = s_base
		t0 += 256
		mem64[state + ST_ARENA_END] = t0
		t0 = 0
		mem64[state + ST_SLAB_HEAD] = t0

		// 1. Fast-path allocation (128 bytes inside initial 256-byte slab)
		a0 = 128
		invoke alloc
		if r0 ~= s_base then
			a0 = 10
			invoke exit
		end
		t0 = 0x5a
		mem8[r0] = t0
		mem8[r0 + 127] = t0

		// Save exhausted pre-expansion ST_ARENA_CUR (base + 128)
		s_cur1 = mem64[state + ST_ARENA_CUR]

		// 2. First slow-path slab expansion (512 > 128 remaining -> fresh 1 MiB slab)
		a0 = 512
		invoke alloc
		s_p1 = r0
		// Guard against #96: must NOT return old ST_ARENA_CUR!
		if s_p1 == s_cur1 then
			a0 = 20
			invoke exit
		end
		// Must equal ST_SLAB_HEAD + SLAB_HDR_SIZE and be 8-byte aligned
		t0 = mem64[state + ST_SLAB_HEAD]
		if t0 == 0 then
			a0 = 21
			invoke exit
		end
		t1 = t0
		t1 += SLAB_HDR_SIZE
		if s_p1 ~= t1 then
			a0 = 22
			invoke exit
		end
		t1 = s_p1
		t1 &= 7
		if t1 ~= 0 then
			a0 = 23
			invoke exit
		end
		// Must be zeroed and writable across all 512 bytes
		t1 = mem64[s_p1]
		if t1 ~= 0 then
			a0 = 24
			invoke exit
		end
		t1 = 0x77
		mem8[s_p1] = t1
		mem8[s_p1 + 511] = t1
		// Active bump slab must have switched to the new 1 MiB slab
		s_cur1 = mem64[state + ST_ARENA_CUR]
		t1 = s_p1
		t1 += 512
		if s_cur1 ~= t1 then
			a0 = 25
			invoke exit
		end
		s_end1 = mem64[state + ST_ARENA_END]
		movi @a1, ARENA_SLAB_MIN
		t1 = t0
		t1 += a1
		if s_end1 ~= t1 then
			a0 = 26
			invoke exit
		end

		// 3. Oversized slow-path expansion (2 MiB > ARENA_SLAB_MIN)
		// Its tiny tail (< 16 KiB) is smaller than the ~1 MiB remaining in the active slab,
		// so active ST_ARENA_CUR / ST_ARENA_END MUST remain on the previous 1 MiB slab!
		movi @a0, 2097152
		invoke alloc
		s_p2 = r0
		if s_p2 == s_cur1 then
			a0 = 30
			invoke exit
		end
		t0 = mem64[state + ST_SLAB_HEAD]
		t1 = t0
		t1 += SLAB_HDR_SIZE
		if s_p2 ~= t1 then
			a0 = 31
			invoke exit
		end
		t1 = mem64[s_p2]
		if t1 ~= 0 then
			a0 = 32
			invoke exit
		end
		t1 = 0x33
		mem8[s_p2] = t1
		movi @t0, 2097151
		mem8[s_p2 + t0] = t1
		// Active bump slab must NOT have been replaced
		t0 = mem64[state + ST_ARENA_CUR]
		if t0 ~= s_cur1 then
			a0 = 33
			invoke exit
		end
		t0 = mem64[state + ST_ARENA_END]
		if t0 ~= s_end1 then
			a0 = 34
			invoke exit
		end

		a0 = 0
		invoke exit
	end

align 4096
text_end:
rw_state      = text_end
rw_init_arena = text_end + 64
mem_end       = text_end + 4096
EOF
	} > "$TMP/test_${variant}.asm"

	"$KY" build --target sysv_x64 "$TMP/test_${variant}.asm" -o "$TMP/test_${variant}_x64"
	"$KY" build --target aapcs64  "$TMP/test_${variant}.asm" -o "$TMP/test_${variant}_a64"
	chmod +x "$TMP/test_${variant}_x64" "$TMP/test_${variant}_a64"

	if [ "$HOST_ABI" = "sysv_x64" ]; then
		"$TMP/test_${variant}_x64"
		echo "  PASS: ${variant} slab expansion runtime (sysv_x64 native)"
		if command -v qemu-aarch64 >/dev/null 2>&1; then
			qemu-aarch64 "$TMP/test_${variant}_a64"
			echo "  PASS: ${variant} slab expansion runtime (aapcs64 via qemu-aarch64)"
		fi
	else
		"$TMP/test_${variant}_a64"
		echo "  PASS: ${variant} slab expansion runtime (aapcs64 native)"
	fi
done
echo "PASS: all Ruby EXE1 tests passed."
