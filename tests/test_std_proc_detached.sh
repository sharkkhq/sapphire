#!/usr/bin/env bash
# Issue #291: detached process policy, lifecycle, and error synchronization.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
source "$ROOT/tests/test_common.sh"
TMP="$(mktemp -d /tmp/opencode/test_std_proc_detached.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_proc_detached.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

cd "$ROOT"
echo "=== Issue #291: zero-byte imports and six-ABI proofs ==="
cat > "$TMP/import.asm" <<'EOF'
import "std/os/proc.asm" as proc
assert proc.DetachedProc.SIZE == 48
assert proc.DetachedSpawn.SIZE == 64
assert proc.DETACHED_STDIO_INHERIT == 1
EOF
for target in sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/import.asm" -o "$TMP/import.$target"
	[ ! -s "$TMP/import.$target" ]
done
# The first helper is a branch destination even if the preceding region ended
# in a byte string. Exercise the raw platform module without facade alignment.
cat > "$TMP/unaligned.asm" <<'EOF'
import "std/os/linux_proc.asm" as proc
byte 0
emit proc.text
assert (proc._detached_exit_group & 3) == 0
EOF
"$SAPPHIRE" build --target aapcs64 "$TMP/unaligned.asm" -o "$TMP/unaligned"
"$SAPPHIRE" check --profile stdlib --target sysv_x64,aapcs64 std/os/linux_proc.asm >/dev/null
"$SAPPHIRE" check --profile stdlib --target darwin_x64,darwin_a64 std/os/darwin_proc.asm >/dev/null
"$SAPPHIRE" check --profile stdlib --target win64_x64,win64_a64 std/os/win32_proc_detached.asm >/dev/null
"$SAPPHIRE" check --profile stdlib --target sysv_x64,aapcs64,darwin_x64,darwin_a64,win64_x64,win64_a64 std/os/proc.asm >/dev/null

echo "=== Linux: all closed-stdio masks, exact exec errors, session and cwd ==="
for mask in 0 1 2 3 4 5 6 7; do
	RUN_FILE="$TMP/child-$mask.txt"
	CWD_FILE="$TMP/cwd-$mask.txt"
	MARKER="$TMP/done-$mask.txt"
	CHILD_CMD="echo stdio-$mask; for n in \$(seq 1 200); do test -e 'parent-exited-$mask' && break; sleep 0.01; done; test -e 'parent-exited-$mask' || exit 1; echo \$\$ \$PPID \$(ps -o sid= -p \$\$ | tr -d ' ') > '$RUN_FILE'; pwd > '$CWD_FILE'; echo done > '$MARKER'; exit 7"
	cat > "$TMP/linux-$mask.asm" <<EOF
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as proc
pin rt @ sysv_x64:r15, aapcs64:x28
org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=mem_end)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r @ abi.ret0, t @ abi.t0
		frame locals(out: proc.DetachedProc) align 16
			// Close the selected standard descriptors before spawn.
			if_arch x86
$([ $((mask & 1)) -ne 0 ] && printf '				mov edi, 0\n				mov eax, 3\n				syscall\n')
$([ $((mask & 2)) -ne 0 ] && printf '				mov edi, 1\n				mov eax, 3\n				syscall\n')
$([ $((mask & 4)) -ne 0 ] && printf '				mov edi, 2\n				mov eax, 3\n				syscall\n')
			elseif_arch aarch64
$([ $((mask & 1)) -ne 0 ] && printf '				mov x0, 0\n				mov x8, 57\n				svc 0\n')
$([ $((mask & 2)) -ne 0 ] && printf '				mov x0, 1\n				mov x8, 57\n				svc 0\n')
$([ $((mask & 4)) -ne 0 ] && printf '				mov x0, 2\n				mov x8, 57\n				svc 0\n')
			end
			addr_stack @a0, frame.out
			invoke proc.detached_query
			if r ~= 0 then
				invoke _fail
			end
			t:32 = mem32[stack + frame.out + proc.DetachedProc.status]
			if t:32 ~= 0 then
				invoke _fail
			end
			addr @a0, opts
			addr_stack @a1, frame.out
			invoke proc.spawn_detached
			if r <=s 0 then
				invoke _fail
			end
			t = mem64[stack + frame.out + proc.DetachedProc.pid]
			if r ~= t then
				invoke _fail
			end
			t = mem64[stack + frame.out + proc.DetachedProc.session]
			if r ~= t then
				invoke _fail
			end
			addr @a0, bad_opts
			addr_stack @a1, frame.out
			invoke proc.spawn_detached
			t = -2
			if r ~= t then
				invoke _fail
			end
			t = mem64[stack + frame.out + proc.DetachedProc.pid]
			if t ~= 0 then
				invoke _fail
			end
			addr_stack @a0, frame.out
			invoke proc.detached_close
			if r ~= 0 then
				invoke _fail
			end
			a0 = 0
			invoke proc.exit
		end
	end
_fail:
	do
		let a0 @ abi.arg0
		a0 = 90
		invoke proc.exit
	end
opts:
	qword shell
	qword argv
	qword 0
	qword cwd
	qword 0
	qword 0
	qword 0
	dword 0
	dword 0
bad_opts:
	qword missing
	qword bad_argv
	qword 0
	qword 0
	qword 0
	qword 0
	qword 0
	dword 0
	dword 0
argv: qword shell, dash_c, child_cmd, 0
bad_argv: qword missing, 0
shell: cstr "/bin/sh"
missing: cstr "$TMP/missing-$mask"
dash_c: cstr "-c"
child_cmd: cstr "$CHILD_CMD"
cwd: cstr "$TMP"
emit proc.text
text_end:
align 4096
mem_end:
EOF
	"$SAPPHIRE" build --target sysv_x64 "$TMP/linux-$mask.asm" -o "$TMP/linux-$mask-x64"
	chmod +x "$TMP/linux-$mask-x64"
	"$TMP/linux-$mask-x64" >"$TMP/stdout-$mask" 2>"$TMP/stderr-$mask"
	touch "$TMP/parent-exited-$mask"
	for _ in {1..200}; do
		[ -s "$RUN_FILE" ] && [ -s "$CWD_FILE" ] && [ -s "$MARKER" ] && break
		sleep 0.01
	done
	[ -s "$RUN_FILE" ] && [ -s "$CWD_FILE" ] && [ -s "$MARKER" ]
	read -r child_pid parent_pid child_sid < "$RUN_FILE"
	[ "$child_pid" -eq "$child_sid" ]
	[ "$parent_pid" -ne "$child_pid" ]
	[ "$(cat "$CWD_FILE")" = "$TMP" ]
	# The default detached path redirects stdio for every closed/open combination.
	[ ! -s "$TMP/stdout-$mask" ]
	[ ! -s "$TMP/stderr-$mask" ]
done

echo "=== Win64 x64 PE fixture build and section layout ==="
"$SAPPHIRE" build --target win64_x64 --no-prune tests/windows/detached.asm -o "$TMP/issue_291_win64_x64.exe"
[ -s "$TMP/issue_291_win64_x64.exe" ]
if command -v llvm-objdump >/dev/null; then
	llvm-objdump -h "$TMP/issue_291_win64_x64.exe" | awk '/\.text/ {if ($4 != "0000000140001000") exit 1} /\.rdata/ {if ($4 != "0000000140003000") exit 1} /\.data/ {if ($4 != "0000000140004000") exit 1}'
fi
if [ "${RUN_WIN64_FIXTURE:-0}" -eq 1 ]; then
	win64_detect
	cp "$TMP/issue_291_win64_x64.exe" "$WIN64_TEMP_UNIX/issue_291_win64_x64.exe"
	cmd.exe /c "\"$(wslpath -w "$WIN64_TEMP_UNIX/issue_291_win64_x64.exe")\""
fi
echo "PASS: issue #291 detached process suite"
