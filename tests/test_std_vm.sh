#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_vm.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee (sysv_x64, aapcs64, darwin_a64, darwin_x64, win64_x64, win64_a64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/os/vm.asm" as vm
EOF

for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: Import-only emits 0 bytes across all 6 targets."

echo "=== 2. Formatter Check ==="
FMT_OUT=$("$KY" check --target sysv_x64 --fmt "$ROOT/std/os/vm.asm" 2>&1)
if ! printf '%s\n' "$FMT_OUT" | grep -q '0 violated, 0 unproven, 0 findings'; then
	printf '%s\n' "$FMT_OUT"
	echo "FAIL: sapphire check --fmt reported findings on std/os/vm.asm"
	exit 1
fi
echo "PASS: std/os/vm.asm passes canonical single-tab formatter check."

echo "=== 3. Contract & Pin-Safety Verification (Linux pinned r15/x28, Darwin, Win64) ==="
cat > "$TMP/check_linux.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/os/vm.asm" as vm

org 0x400000
emit vm.text
EOF

OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/check_linux.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
	printf '%s\n' "$OUT"
	echo "FAIL: Linux contract/pin-safety check had VIOLATED or UNPROVEN entries"
	exit 1
fi
OK_CNT=$(printf '%s\n' "$OUT" | grep -c '6 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$OK_CNT" -ne 2 ]; then
	printf '%s\n' "$OUT"
	echo "FAIL: Linux contract/pin-safety check did not report 6 proven, 0 findings on BOTH sysv_x64 and aapcs64"
	exit 1
fi
echo "PASS: Linux contracts + pin-safety (sysv_x64, aapcs64): 6 PROVEN each, 0 findings."

cat > "$TMP/check_darwin.asm" <<'EOF'
import "std/os/vm.asm" as vm

org 0x100000000
emit vm.text
EOF

OUT=$("$KY" check --target darwin_a64,darwin_x64 --contracts "$TMP/check_darwin.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
	printf '%s\n' "$OUT"
	echo "FAIL: Darwin contract check had VIOLATED or UNPROVEN entries"
	exit 1
fi
OK_CNT=$(printf '%s\n' "$OUT" | grep -c '6 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$OK_CNT" -ne 2 ]; then
	printf '%s\n' "$OUT"
	echo "FAIL: Darwin contract check did not report 6 proven, 0 findings on BOTH darwin_a64 and darwin_x64"
	exit 1
fi
echo "PASS: Darwin contracts (darwin_a64, darwin_x64): 6 PROVEN each, 0 findings."

cat > "$TMP/check_win64.asm" <<'EOF'
import "std/os/vm.asm" as vm

org 0x1000
emit vm.text
align 8
emit vm.iat
align 4
emit vm.idt
align 8
emit vm.rdata
EOF

OUT=$("$KY" check --target win64_x64,win64_a64 --contracts "$TMP/check_win64.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
	printf '%s\n' "$OUT"
	echo "FAIL: Win64 contract check had VIOLATED or UNPROVEN entries"
	exit 1
fi
OK_CNT=$(printf '%s\n' "$OUT" | grep -c '4 proven, 0 violated, 0 unproven, 0 findings' || true)
if [ "$OK_CNT" -ne 2 ]; then
	printf '%s\n' "$OUT"
	echo "FAIL: Win64 contract check did not report 4 proven, 0 findings on BOTH win64_x64 and win64_a64"
	exit 1
fi
echo "PASS: Win64 contracts (win64_x64, win64_a64): 4 PROVEN each, 0 findings."

echo "=== 4. Dual-Arch Linux Runtime Test (sysv_x64 + aapcs64) ==="
cat > "$TMP/test_vm_rt.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/vm.asm" as vm

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit vm.text

contract exit_with
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

exit_with:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ptr @ abi.s0, i @ abi.s1, lim @ abi.s2, mask @ abi.s3

		// 1. vm.alloc_rw(0) -> 0
		a0 = 0
		invoke vm.alloc_rw
		if r0 ~= 0 then
			a0 = 1
			invoke exit_with
		end

		// 2. vm.alloc_rw(8192) -> non-null, page-aligned, zeroed
		a0 = 8192
		invoke vm.alloc_rw
		if r0 == 0 then
			a0 = 2
			invoke exit_with
		end
		ptr = r0
		t0 = ptr
		t0 &= 4095
		if t0 ~= 0 then
			a0 = 3
			invoke exit_with
		end

		// Verify all 8192 bytes are zeroed
		lim = 8192
		i = 0
		while i <u lim do
			t0 = mem64[ptr + i]
			if t0 ~= 0 then
				a0 = 4
				invoke exit_with
			end
			i += 8
		end

		// Write deterministic pattern across both pages (0..8192)
		mask = 0x5A
		i = 0
		while i <u lim do
			t0 = i
			t0 ^= mask
			mem8[ptr + i] = t0
			i += 1
		end

		// Verify pattern before remap
		i = 0
		while i <u lim do
			t0 = mem8[ptr + i]
			t1 = i
			t1 ^= mask
			t1 &= 0xFF
			if t0 ~= t1 then
				a0 = 5
				invoke exit_with
			end
			i += 1
		end

		// 3. vm.remap invalid edge cases -> 0
		a0 = 0
		a1 = 8192
		a2 = 16384
		invoke vm.remap
		if r0 ~= 0 then
			a0 = 6
			invoke exit_with
		end

		a0 = ptr
		a1 = 8192
		a2 = 0
		invoke vm.remap
		if r0 ~= 0 then
			a0 = 7
			invoke exit_with
		end

		// 4. vm.remap(ptr, 8192, 16384) -> grows mapping & preserves first 8192 bytes
		a0 = ptr
		a1 = 8192
		a2 = 16384
		invoke vm.remap
		if r0 == 0 then
			a0 = 8
			invoke exit_with
		end
		ptr = r0
		t0 = ptr
		t0 &= 4095
		if t0 ~= 0 then
			a0 = 9
			invoke exit_with
		end

		// Verify first 8192 bytes preserved
		lim = 8192
		mask = 0x5A
		i = 0
		while i <u lim do
			t0 = mem8[ptr + i]
			t1 = i
			t1 ^= mask
			t1 &= 0xFF
			if t0 ~= t1 then
				a0 = 10
				invoke exit_with
			end
			i += 1
		end

		// Write pattern into grown pages (8192..16384)
		lim = 16384
		mask = 0xA5
		i = 8192
		while i <u lim do
			t0 = i
			t0 ^= mask
			mem8[ptr + i] = t0
			i += 1
		end

		// 5. vm.protect(ptr, 16384, PROT_READ) -> 0, data still readable
		a0 = ptr
		a1 = 16384
		a2 = vm.PROT_READ
		invoke vm.protect
		if r0 ~= 0 then
			a0 = 11
			invoke exit_with
		end

		// Verify first 8192 bytes still readable
		lim = 8192
		mask = 0x5A
		i = 0
		while i <u lim do
			t0 = mem8[ptr + i]
			t1 = i
			t1 ^= mask
			t1 &= 0xFF
			if t0 ~= t1 then
				a0 = 12
				invoke exit_with
			end
			i += 1
		end

		// Verify second 8192 bytes still readable
		lim = 16384
		mask = 0xA5
		i = 8192
		while i <u lim do
			t0 = mem8[ptr + i]
			t1 = i
			t1 ^= mask
			t1 &= 0xFF
			if t0 ~= t1 then
				a0 = 13
				invoke exit_with
			end
			i += 1
		end

		// 6. vm.protect(ptr, 16384, PROT_READ | PROT_WRITE) -> 0, writable again
		a0 = ptr
		a1 = 16384
		a2 = vm.PROT_READ | vm.PROT_WRITE
		invoke vm.protect
		if r0 ~= 0 then
			a0 = 14
			invoke exit_with
		end

		movi @t0, 0x123456789ABCDEF0
		lim = 16376
		mem64[ptr] = t0
		mem64[ptr + lim] = t0
		t1 = mem64[ptr]
		if t1 ~= t0 then
			a0 = 15
			invoke exit_with
		end
		t1 = mem64[ptr + lim]
		if t1 ~= t0 then
			a0 = 16
			invoke exit_with
		end

		// 7. vm.free(ptr, 16384) -> 0
		a0 = ptr
		a1 = 16384
		invoke vm.free
		if r0 ~= 0 then
			a0 = 17
			invoke exit_with
		end

		a0 = 0
		invoke exit_with
	end

text_end:
align 4096
mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_vm_rt.asm" -o "$TMP/test_vm_x64"
chmod +x "$TMP/test_vm_x64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/test_vm_x64"
	echo "PASS: sysv_x64 runtime test exited 0."
else
	echo "SKIP: sysv_x64 runtime (no native x64 or qemu-x86_64)"
fi

"$KY" build --target aapcs64 "$TMP/test_vm_rt.asm" -o "$TMP/test_vm_a64"
chmod +x "$TMP/test_vm_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/test_vm_a64"
	echo "PASS: aapcs64 runtime test exited 0."
else
	echo "SKIP: aapcs64 runtime (no native a64 or qemu-aarch64)"
fi

echo "ALL std/os/vm.asm TESTS PASSED!"
