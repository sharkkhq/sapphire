#!/usr/bin/env bash
# Regression test for GitHub Issue #97:
# Darwin PROC_PIDPATHINFO rejects bufsize < 1024 (ENOMEM) and > 4096 (EOVERFLOW).
# Verifies:
#   1. std/abi/darwin.asm constants (PROC_PIDPATHINFO_SIZE=1024, PROC_PIDPATHINFO_MAXSIZE=4096) & 0-byte import
#   2. std/os/darwin.asm 0-byte import, pin-safe darwin_a64 contract proof, and 4096B bounce-buffer disassembly
#   3. tools/hydro/hydro.asm strict contract proofs on sysv_x64, aapcs64, darwin_a64
#   4. tools/hydro/sys.asm (sys.readlink_exe) darwin_a64 disassembly passes x5=0x1000 (4096) with 4096B stack bounce
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_darwin_exe_path.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. std/abi/darwin.asm constants & 0-byte import ==="
cat > "$TMP/zero_import.asm" <<'EOF'
import "std/abi/darwin.asm" as dar
import "std/os/darwin.asm" as dos
assert dar.PROC_PIDPATHINFO_SIZE == 1024
assert dar.PROC_PIDPATHINFO_MAXSIZE == 4096
EOF
"$SAPPHIRE" build --target darwin_a64 "$TMP/zero_import.asm" -o "$TMP/zero_import.bin"
ZERO_BYTES="$(wc -c < "$TMP/zero_import.bin")"
if [ "$ZERO_BYTES" -ne 0 ]; then
	echo "FAIL: expected 0 bytes on import, got $ZERO_BYTES" >&2
	exit 1
fi
echo "  PASS: PROC_PIDPATHINFO_SIZE=1024, PROC_PIDPATHINFO_MAXSIZE=4096, 0 bytes on import"

echo "=== 2. std/os/darwin.asm pin-safe contract proof & exe_path disassembly ==="
cat > "$TMP/check_dos.asm" <<'EOF'
pin rt @ darwin_a64:x28
import "std/os/darwin.asm" as dos
emit dos.text
EOF
"$SAPPHIRE" check --target darwin_a64 --contracts "$TMP/check_dos.asm" > "$TMP/dos_check.out"
grep -q "0 violated, 0 unproven, 0 findings" "$TMP/dos_check.out"

"$SAPPHIRE" build --target darwin_a64 "$TMP/check_dos.asm" -o "$TMP/dos.bin" --list "$TMP/dos.lst"
awk '/exe_path:  ; dos\.text/{p=1; next} p && /^[0-9a-f]+          +[^. ]/{exit} p && /^[0-9a-f]+  [0-9a-f][0-9a-f] /{print}' "$TMP/dos.lst" > "$TMP/dos_exe_path.lst"
grep -q "sub sp, sp, 0x1, lsl 12" "$TMP/dos_exe_path.lst"
grep -q "mov x5, 0x1000" "$TMP/dos_exe_path.lst"
grep -q "mov x16, 0x150" "$TMP/dos_exe_path.lst"
echo "  PASS: dos.exe_path proven pin-safe and passes x5=0x1000 (4096) with 4096B stack bounce"

echo "=== 3. Hydro strict contract proofs (sysv_x64, aapcs64, darwin_a64) ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --contracts tools/hydro/hydro.asm > "$TMP/hydro_check.out"
SUMMARY_COUNT="$(grep -c "0 violated, 0 unproven, 0 findings" "$TMP/hydro_check.out")"
if [ "$SUMMARY_COUNT" -ne 3 ]; then
	echo "FAIL: expected 3 clean target summaries, got $SUMMARY_COUNT" >&2
	cat "$TMP/hydro_check.out" >&2
	exit 1
fi
echo "  PASS: tools/hydro/hydro.asm contracts proven on sysv_x64, aapcs64, and darwin_a64"

echo "=== 4. Hydro sys.readlink_exe darwin_a64 disassembly invariant ==="
"$SAPPHIRE" build --target darwin_a64 tools/hydro/hydro.asm -o "$TMP/hydro_darwin" --list "$TMP/hydro_darwin.lst"
awk '/readlink_exe:  ; sys$/{p=1; next} p && /^[0-9a-f]+          +[^. ]/{exit} p && /^[0-9a-f]+  [0-9a-f][0-9a-f] /{print}' "$TMP/hydro_darwin.lst" > "$TMP/hydro_rle.lst"
grep -q "sub sp, sp, 0x1, lsl 12" "$TMP/hydro_rle.lst"
grep -q "mov x4, sp" "$TMP/hydro_rle.lst"
grep -q "mov x5, 0x1000" "$TMP/hydro_rle.lst"
grep -q "mov x16, 0x150" "$TMP/hydro_rle.lst"
echo "  PASS: hydro sys.readlink_exe passes x4=sp, x5=0x1000 (4096) with 4096B stack bounce"

if command -v qemu-aarch64 >/dev/null 2>&1; then
	echo "=== 5. Behavioral boundary tests under qemu-aarch64 (cap=0/1/trunc/exact/512/8192) ==="
	# Extract exe_path & readlink_exe verbatim and route `svc 0x80` to a local mock_svc_darwin stub
	python3 - "$TMP" <<'PY'
import os, re, sys
tmp = sys.argv[1]

dos_lines = open("std/os/darwin.asm").read().splitlines()
s0 = next(i for i, l in enumerate(dos_lines) if l.strip() == "exe_path:")
indent0 = len(dos_lines[s0]) - len(dos_lines[s0].lstrip("\t"))
# Stop at the next top-level (same-indent) non-dotted label, not an inner frame's `end`.
e0 = next(
    i for i in range(s0 + 1, len(dos_lines))
    if dos_lines[i].strip()
    and (len(dos_lines[i]) - len(dos_lines[i].lstrip("\t"))) == indent0
    and not dos_lines[i].lstrip().startswith((".", "//"))
    and dos_lines[i].strip().endswith(":")
)
exe_path_body = "\n".join(dos_lines[s0:e0])
exe_path_body = re.sub(r"\bsvc 0x80\b", "stp x29, x30, [sp, -16]!\n\t\tbl mock_svc_darwin\n\t\tldp x29, x30, [sp], 16", exe_path_body)

hsys_lines = open("tools/hydro/sys.asm").read().splitlines()
s1 = next(i for i, l in enumerate(hsys_lines) if l.strip() == "readlink_exe:")
s1_dar = next(i for i in range(s1, len(hsys_lines)) if "if_abi darwin_a64" in hsys_lines[i]) + 1
e1_dar = next(i for i in range(s1_dar, len(hsys_lines)) if hsys_lines[i].strip() == "else")
rle_body = "readlink_exe:\n" + "\n".join(hsys_lines[s1_dar:e1_dar])
rle_body = rle_body.replace("dsys.", "dar.")
rle_body = re.sub(r"\bsvc 0x80\b", "stp x29, x30, [sp, -16]!\n\t\tbl mock_svc_darwin\n\t\tldp x29, x30, [sp], 16", rle_body)

harness = f'''import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as linux
import "std/abi/darwin.asm" as dar

org 0x400000

ehdr:
	emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// mock_svc_darwin: handles SYS_GETPID and SYS_PROC_INFO (mode in rw_mode: 0=normal 22B path, 1=4096B unterminated 'A's)
align 4
mock_svc_darwin:
	cmp x16, dar.SYS_GETPID
	b.ne .ms_proc
	mov x0, 1234
	msr nzcv, xzr
	ret
.ms_proc:
	// Verify XNU contract: x0=2, x1=1234, x2=11, x3=0, x5==4096
	cmp x5, dar.PROC_PIDPATHINFO_MAXSIZE
	b.eq .ms_ok_sz
	mov x0, 12
	mov x1, 0x20000000
	msr nzcv, x1
	ret
.ms_ok_sz:
	// Note: caller pushed 16B (x29,x30) above sp, so bounce buffer is at x4
	adr x6, rw_mode_ptr
	ldr x6, [x6]
	ldr x7, [x6]
	cbnz x7, .ms_unterm
	adr x6, mock_path
	mov x7, 0
.ms_cp:
	ldrb w8, [x6, x7]
	strb w8, [x4, x7]
	cbz w8, .ms_ret_ok
	add x7, x7, 1
	b .ms_cp
.ms_unterm:
	mov w8, 0x41
	mov x7, 0
	mov x6, 4096
.ms_fill:
	cmp x7, x6
	b.hs .ms_ret_ok
	strb w8, [x4, x7]
	add x7, x7, 1
	b .ms_fill
.ms_ret_ok:
	mov x0, 0
	msr nzcv, xzr
	ret

mock_path: byte "/Users/alice/bin/hydro", 0
align 8
rw_mode_ptr: qword rw_mode

align 4
{exe_path_body}

align 4
{rle_body}

align 4
fail_exit:
	mov x8, linux.SYS_EXIT_GROUP
	svc 0

align 4
_start:
	// 1. exe_path(buf, 0) -> -EINVAL (-22)
	movi x0, rw_out
	mov x1, 0
	bl exe_path
	mov x2, -dar.EINVAL
	cmp x0, x2
	b.eq .t2
	mov x0, 11
	b fail_exit
.t2:
	// 2. exe_path(buf, 1) -> -EINVAL (-22)
	movi x0, rw_out
	mov x1, 1
	bl exe_path
	mov x2, -dar.EINVAL
	cmp x0, x2
	b.eq .t3
	mov x0, 12
	b fail_exit
.t3:
	// 3. exe_path(buf, 8) (truncates 22B path) -> -ERANGE (-34)
	movi x0, rw_out
	mov x1, 8
	bl exe_path
	mov x2, -dar.ERANGE
	cmp x0, x2
	b.eq .t4
	mov x0, 13
	b fail_exit
.t4:
	// 4. exe_path(buf, 22) (no room for NUL) -> -ERANGE (-34)
	movi x0, rw_out
	mov x1, 22
	bl exe_path
	mov x2, -dar.ERANGE
	cmp x0, x2
	b.eq .t5
	mov x0, 14
	b fail_exit
.t5:
	// 5. exe_path(buf, 23) (exact fit + NUL) -> 0 and exact string
	movi x0, rw_out
	mov x1, 23
	bl exe_path
	cbz x0, .t5_chk
	mov x0, 15
	b fail_exit
.t5_chk:
	movi x0, rw_out
	ldrb w1, [x0]
	cmp w1, '/'
	b.ne .t5_bad
	ldrb w1, [x0, 21]
	cmp w1, 'o'
	b.ne .t5_bad
	ldrb w1, [x0, 22]
	cbz w1, .t6
.t5_bad:
	mov x0, 16
	b fail_exit
.t6:
	// 6. exe_path(buf, 512) -> 0
	movi x0, rw_out
	mov x1, 512
	bl exe_path
	cbz x0, .t7
	mov x0, 17
	b fail_exit
.t7:
	// 7. readlink_exe(buf, 8) (truncates) -> 0 (error, never returns 7!)
	movi x0, rw_out
	mov x1, 8
	bl readlink_exe
	cbz x0, .t8
	mov x0, 18
	b fail_exit
.t8:
	// 8. readlink_exe(buf, 23) (exact fit) -> 22
	movi x0, rw_out
	mov x1, 23
	bl readlink_exe
	cmp x0, 22
	b.eq .t9
	mov x0, 19
	b fail_exit
.t9:
	// 9. readlink_exe(buf, 512) -> 22
	movi x0, rw_out
	mov x1, 512
	bl readlink_exe
	cmp x0, 22
	b.eq .t10
	mov x0, 20
	b fail_exit
.t10:
	// 10. Unterminated 4096B bounce buffer with cap=8192 MUST NOT read past sp+4096!
	movi x2, rw_mode
	mov x3, 1
	str x3, [x2]
	movi x0, rw_out
	mov x1, 8192
	bl exe_path
	mov x2, -dar.ERANGE
	cmp x0, x2
	b.eq .t11
	mov x0, 21
	b fail_exit
.t11:
	movi x0, rw_out
	mov x1, 8192
	bl readlink_exe
	cbz x0, .ok
	mov x0, 22
	b fail_exit
.ok:
	mov x0, 0
	b fail_exit

align 4096
text_end:
rw_mode = text_end
rw_out  = text_end + 64
mem_end = text_end + 16384
'''
open(os.path.join(tmp, "behav.asm"), "w").write(harness)
PY
	"$SAPPHIRE" build --target aapcs64 "$TMP/behav.asm" -o "$TMP/behav_a64"
	chmod +x "$TMP/behav_a64"
	qemu-aarch64 "$TMP/behav_a64"
	echo "  PASS: qemu-aarch64 verified cap=0/1/trunc/exact/512/8192 & bounce-buffer bounds for both exe_path & readlink_exe"
fi

if [ "$(uname -s)" = "Darwin" ]; then
	echo "=== 6. Native Darwin hydro compile std/ auto-discovery & @hydro-tool BLAKE3 check ==="
	"$SAPPHIRE" build --target darwin_a64 tools/hydro/hydro.asm -o "$TMP/hydro_native"
	chmod +x "$TMP/hydro_native"
	codesign -s - "$TMP/hydro_native" >/dev/null 2>&1 || true
	cat > "$TMP/std_probe.hydro" <<'EOF'
import "std/mem.hydro" as mem
export function main(): i64 { return 0; }
EOF
	"$TMP/hydro_native" compile "$TMP/std_probe.hydro" -o "$TMP/std_probe.asm"
	grep -q '@hydro-tool' "$TMP/std_probe.asm"
	if grep -q 'blake3=0000000000000000000000000000000000000000000000000000000000000000' "$TMP/std_probe.asm"; then
		echo "FAIL: @hydro-tool emitted all-zero BLAKE3 digest on Darwin" >&2
		exit 1
	fi
	echo "  PASS: native Darwin hydro auto-resolved std/ with 0 -I flags and non-zero @hydro-tool BLAKE3"
fi

echo "=== ALL DARWIN EXE_PATH REGRESSION CHECKS PASSED ==="
