#!/usr/bin/env bash
# tests/test_std_cli.sh — Dual-arch verification of std/cli.hydro (Issue #133)
# Verifies:
#   1. 0-byte import guarantee & Layer 1 freestanding purity (no imports, no syscalls, pin-safe)
#   2. Strict direct check (--no-simd --contracts --lint --fmt --pin-safe) across sysv_x64,aapcs64,darwin_a64
#   3. Combined pin-safe contract proof under pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28
#   4. Hydro FFI verification (./hydro check calling all 6 exported cli.* functions)
#   5. Dual-arch runtime verification (native sysv_x64 + qemu-aarch64) covering:
#      has_flag, find_flag, positional, cmdline_has_flag, cmdline_find_flag, env_get,
#      token/quote boundaries, \" and \\ escapes, --flag=value, "--" sentinel, null & bounds checks.
set -euo pipefail
ulimit -c 0 2>/dev/null || true
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_cli.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only Zero-Byte & Layer 1 Freestanding Checks ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/cli.hydro" as cli
EOF

for target in sysv_x64 aapcs64 darwin_a64; do
	./sapphire build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done

if grep -qE '^\s*import\b' std/cli.hydro; then
	echo "FAIL: std/cli.hydro must have zero imports (Layer 1 freestanding)"
	exit 1
fi
if grep -qE '(^|[^a-zA-Z0-9_])(svc|syscall|sys_trap)([^a-zA-Z0-9_]|$)' std/cli.hydro; then
	echo "FAIL: std/cli.hydro contains svc/syscall/sys_trap (must be Layer 1 freestanding)"
	exit 1
fi
if sed 's://.*::' std/cli.hydro | grep -qE '\b(abi\.s5|r15|x28)\b'; then
	echo "FAIL: std/cli.hydro must not touch abi.s5 / r15 / x28 (must be pin-safe)"
	exit 1
fi
echo "PASS: std/cli.hydro emits 0 bytes on import, has 0 imports/syscalls, and is pin-safe!"

echo "=== 2. Direct Check (--no-simd --contracts --lint --fmt --pin-safe) ==="
./sapphire check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe std/cli.hydro
echo "PASS: Direct check passed with 0 findings across sysv_x64, aapcs64, darwin_a64!"

echo "=== 3. Combined Pin-Safe Contract Proof (pin rt @ r15/x28) ==="
cat > "$TMP/check_cli.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28
import "std/cli.hydro" as cli

org 0x400000
emit cli.text
EOF

check_out=$(./sapphire check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts "$TMP/check_cli.asm")
printf '%s\n' "$check_out"

for target in sysv_x64 aapcs64 darwin_a64; do
	summary=$(printf '%s\n' "$check_out" | awk -v t="# target: $target" '
		$0 == t { in_t = 1; next }
		/^# target: / { in_t = 0 }
		in_t && /^# check summary:/ { print }
	')
	if [ -z "$summary" ]; then
		echo "FAIL: missing check summary for $target"
		exit 1
	fi
	if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [6-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$'; then
		echo "FAIL: unexpected check summary for $target: $summary"
		exit 1
	fi
done
echo "PASS: All 6 contracts PROVEN with 0 violated, 0 unproven, 0 findings (with pin rt)!"

echo "=== 4. Hydro FFI Verification (./hydro check) ==="
if [ -x ./hydro ]; then
	cat > "$TMP/check_cli.hydro" <<'EOF'
import "std/cli.hydro" as cli

region text
	function test_all(argc: u64, argv: **const u8, envp: **const u8, cmd: *const u8, flg: *const u8, buf: *u8): u64
		local a: u64 = cli.has_flag(argc, argv, flg)
		local b: *const u8 = cli.find_flag(argc, argv, flg)
		local p: *const u8 = cli.positional(argc, argv, 0)
		local c: u64 = cli.cmdline_has_flag(cmd, flg)
		local d: *const u8 = cli.cmdline_find_flag(cmd, flg, buf, 64)
		local e: *const u8 = cli.env_get(envp, flg)
		if b == p and d == e then
			return a + c
		end
		return a
	end
end
EOF
	hydro_out=$(./hydro check "$TMP/check_cli.hydro")
	if [ "$hydro_out" != "ok" ]; then
		echo "FAIL: ./hydro check returned: $hydro_out"
		exit 1
	fi
	echo "PASS: ./hydro check passed for all 6 exported cli.* functions!"
else
	echo "SKIP: ./hydro binary not present"
fi

echo "=== 5. Dual-Arch Runtime Verification (sysv_x64 native + aapcs64 qemu) ==="
cat > "$TMP/test_cli_runtime.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/cli.hydro" as cli
import "std/str.hydro" as str_lib

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

contract fail_code
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract _start
	inputs    none
	outputs   none
	clobbers  abi.volatile_gp, abi.s0, abi.s1, abi.s2, flags
	stack_max 256
	stack_net 0
end

fail_code:
	do
		let code @ abi.arg0
		sys_trap sys.SYS_EXIT
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0
		let outp @ abi.s0

		frame save abi.lr, locals(outbuf: u8[128]), align 16
			addr_stack @outp, frame.outbuf

			// =================================================================
			// A. has_flag tests
			// argv_main = ["prog", "-v", "--no-verbose", "--out-dir=nope", "--out", "a.bin", "--mode=fast", "--", "--after", "--k=v"]
			// =================================================================

			// 1. Exact flag match "-v"
			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, f_v
			invoke cli.has_flag
			if res ~= 1 then
				a0 = 1
				invoke fail_code
			end

			// 2. "--no-verbose" must NOT match "-verbose"
			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, f_short_verbose
			invoke cli.has_flag
			if res ~= 0 then
				a0 = 2
				invoke fail_code
			end

			// 3. "--mode=fast" matches "--mode" in has_flag
			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, f_mode
			invoke cli.has_flag
			if res ~= 1 then
				a0 = 3
				invoke fail_code
			end

			// 4. "--out" matches "--out" (and NOT "--out-dir=nope")
			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, f_out
			invoke cli.has_flag
			if res ~= 1 then
				a0 = 4
				invoke fail_code
			end

			// 5. "--after" after "--" must NOT match
			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, f_after
			invoke cli.has_flag
			if res ~= 0 then
				a0 = 5
				invoke fail_code
			end

			// 6. "--k" (from "--k=v" after "--") must NOT match
			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, f_k
			invoke cli.has_flag
			if res ~= 0 then
				a0 = 6
				invoke fail_code
			end

			// 7. Null / empty guards for has_flag
			a0 = 10
			a1 = 0
			addr.near @a2, f_v
			invoke cli.has_flag
			if res ~= 0 then
				a0 = 7
				invoke fail_code
			end

			a0 = 10
			addr.near @a1, argv_main
			a2 = 0
			invoke cli.has_flag
			if res ~= 0 then
				a0 = 8
				invoke fail_code
			end

			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, s_empty
			invoke cli.has_flag
			if res ~= 0 then
				a0 = 9
				invoke fail_code
			end

			// =================================================================
			// B. find_flag tests
			// =================================================================

			// 10. "--out a.bin" skips "--out-dir=nope"
			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, f_out
			invoke cli.find_flag
			if res == 0 then
				a0 = 10
				invoke fail_code
			end
			a0 := res
			addr.near @a1, v_abin
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 11
				invoke fail_code
			end

			// 12. "--mode=fast" returns "fast"
			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, f_mode
			invoke cli.find_flag
			if res == 0 then
				a0 = 12
				invoke fail_code
			end
			a0 := res
			addr.near @a1, v_fast
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 13
				invoke fail_code
			end

			// 14. "--k" after "--" must return 0
			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, f_k
			invoke cli.find_flag
			if res ~= 0 then
				a0 = 14
				invoke fail_code
			end

			// 15. Null / empty guards for find_flag
			a0 = 10
			a1 = 0
			addr.near @a2, f_mode
			invoke cli.find_flag
			if res ~= 0 then
				a0 = 15
				invoke fail_code
			end

			a0 = 10
			addr.near @a1, argv_main
			addr.near @a2, s_empty
			invoke cli.find_flag
			if res ~= 0 then
				a0 = 16
				invoke fail_code
			end

			// =================================================================
			// C. positional tests
			// argv_pos = ["prog", "-v", "--no-verbose", "in.txt", "--mode=fast", "out.txt", "--", "-literal", "--after", "--"]
			// =================================================================

			// 20. positional(0) -> "in.txt"
			a0 = 10
			addr.near @a1, argv_pos
			a2 = 0
			invoke cli.positional
			if res == 0 then
				a0 = 20
				invoke fail_code
			end
			a0 := res
			addr.near @a1, s_in_txt
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 21
				invoke fail_code
			end

			// 22. positional(1) -> "out.txt"
			a0 = 10
			addr.near @a1, argv_pos
			a2 = 1
			invoke cli.positional
			if res == 0 then
				a0 = 22
				invoke fail_code
			end
			a0 := res
			addr.near @a1, s_out_txt
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 23
				invoke fail_code
			end

			// 24. positional(2) -> "-literal" (after "--")
			a0 = 10
			addr.near @a1, argv_pos
			a2 = 2
			invoke cli.positional
			if res == 0 then
				a0 = 24
				invoke fail_code
			end
			a0 := res
			addr.near @a1, s_literal
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 25
				invoke fail_code
			end

			// 26. positional(3) -> "--after" (after "--")
			a0 = 10
			addr.near @a1, argv_pos
			a2 = 3
			invoke cli.positional
			if res == 0 then
				a0 = 26
				invoke fail_code
			end
			a0 := res
			addr.near @a1, f_after
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 27
				invoke fail_code
			end

			// 28. positional(4) -> "--" (second "--" after first "--" is positional)
			a0 = 10
			addr.near @a1, argv_pos
			a2 = 4
			invoke cli.positional
			if res == 0 then
				a0 = 28
				invoke fail_code
			end
			a0 := res
			addr.near @a1, s_dd
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 29
				invoke fail_code
			end

			// 30. positional(5) -> 0 (out of bounds)
			a0 = 10
			addr.near @a1, argv_pos
			a2 = 5
			invoke cli.positional
			if res ~= 0 then
				a0 = 30
				invoke fail_code
			end

			// 31. positional with argv == 0 -> 0
			a0 = 10
			a1 = 0
			a2 = 0
			invoke cli.positional
			if res ~= 0 then
				a0 = 31
				invoke fail_code
			end

			// 32. positional with argc == 1 -> 0
			a0 = 1
			addr.near @a1, argv_pos
			a2 = 0
			invoke cli.positional
			if res ~= 0 then
				a0 = 32
				invoke fail_code
			end

			// =================================================================
			// D. cmdline_has_flag tests
			// =================================================================

			// 40. "app --no-verbose" must NOT match "-verbose"
			addr.near @a0, cmd_no_verbose
			addr.near @a1, f_short_verbose
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 40
				invoke fail_code
			end

			// 41. "app --no-verbose" DOES match "--no-verbose"
			addr.near @a0, cmd_no_verbose
			addr.near @a1, f_no_verbose
			invoke cli.cmdline_has_flag
			if res ~= 1 then
				a0 = 41
				invoke fail_code
			end

			// 42. "app --msg \"do not --delete\"" must NOT match "--delete"
			addr.near @a0, cmd_quoted_del
			addr.near @a1, f_delete
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 42
				invoke fail_code
			end

			// 43. "app --msg \"do not --delete\"" DOES match "--msg"
			addr.near @a0, cmd_quoted_del
			addr.near @a1, f_msg
			invoke cli.cmdline_has_flag
			if res ~= 1 then
				a0 = 43
				invoke fail_code
			end

			// 44. Escaped quotes inside "...": "app --msg \"say \\\"--delete\\\" ok\" --ok"
			addr.near @a0, cmd_escaped_quote
			addr.near @a1, f_delete
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 44
				invoke fail_code
			end

			// 45. Flag after escaped-quote span IS still found ("--ok")
			addr.near @a0, cmd_escaped_quote
			addr.near @a1, f_ok
			invoke cli.cmdline_has_flag
			if res ~= 1 then
				a0 = 45
				invoke fail_code
			end

			// 46. "--" stops scanning in cmdline_has_flag: "app --ok -- --after --k=v"
			addr.near @a0, cmd_dd
			addr.near @a1, f_after
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 46
				invoke fail_code
			end

			addr.near @a0, cmd_dd
			addr.near @a1, f_k
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 47
				invoke fail_code
			end

			addr.near @a0, cmd_dd
			addr.near @a1, f_ok
			invoke cli.cmdline_has_flag
			if res ~= 1 then
				a0 = 48
				invoke fail_code
			end

			// 49. "--key=val" matches "--key" in cmdline_has_flag
			addr.near @a0, cmd_eq
			addr.near @a1, f_key
			invoke cli.cmdline_has_flag
			if res ~= 1 then
				a0 = 49
				invoke fail_code
			end

			// 50. Prefix collision "--ke" must NOT match "--key=val"
			addr.near @a0, cmd_eq
			addr.near @a1, f_ke
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 50
				invoke fail_code
			end

			// 51. Flag at index 0 ("--ok") matches
			addr.near @a0, f_ok
			addr.near @a1, f_ok
			invoke cli.cmdline_has_flag
			if res ~= 1 then
				a0 = 51
				invoke fail_code
			end

			// 52. Quoted standalone "\"--ok\"" must NOT match "--ok"
			addr.near @a0, cmd_quoted_flag
			addr.near @a1, f_ok
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 52
				invoke fail_code
			end

			// 53. Null/empty guards for cmdline_has_flag
			a0 = 0
			addr.near @a1, f_ok
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 53
				invoke fail_code
			end

			addr.near @a0, cmd_dd
			a1 = 0
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 54
				invoke fail_code
			end

			addr.near @a0, cmd_dd
			addr.near @a1, s_empty
			invoke cli.cmdline_has_flag
			if res ~= 0 then
				a0 = 55
				invoke fail_code
			end

			// =================================================================
			// E. cmdline_find_flag tests
			// =================================================================

			// 60. "app --no-verbose val" must NOT match "-verbose"
			addr.near @a0, cmd_no_verbose_val
			addr.near @a1, f_short_verbose
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= 0 then
				a0 = 60
				invoke fail_code
			end

			// 61. "app --msg \"do not --delete\" --ok yes": "--delete" -> 0
			addr.near @a0, cmd_quoted_del_ok
			addr.near @a1, f_delete
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= 0 then
				a0 = 61
				invoke fail_code
			end

			// 62. Extract quoted value "--msg \"do not --delete\"" -> "do not --delete"
			addr.near @a0, cmd_quoted_del_ok
			addr.near @a1, f_msg
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= outp then
				a0 = 62
				invoke fail_code
			end
			a0 := outp
			addr.near @a1, exp_do_not_del
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 63
				invoke fail_code
			end

			// 64. Extract unquoted value after quoted value: "--ok yes" -> "yes"
			addr.near @a0, cmd_quoted_del_ok
			addr.near @a1, f_ok
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= outp then
				a0 = 64
				invoke fail_code
			end
			a0 := outp
			addr.near @a1, exp_yes
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 65
				invoke fail_code
			end

			// 66. Unescape \" and \\ inside quoted value: --msg "say \"hi\" and \\ slash"
			addr.near @a0, cmd_unescape
			addr.near @a1, f_msg
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= outp then
				a0 = 66
				invoke fail_code
			end
			a0 := outp
			addr.near @a1, exp_unescape
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 67
				invoke fail_code
			end

			// 68. Windows path with single backslashes stays intact: --dll "C:\Program Files\app.dll"
			addr.near @a0, cmd_winpath
			addr.near @a1, f_dll
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= outp then
				a0 = 68
				invoke fail_code
			end
			a0 := outp
			addr.near @a1, exp_winpath
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 69
				invoke fail_code
			end

			// 70. "--key=val" in cmdline_find_flag -> "val"
			addr.near @a0, cmd_eq
			addr.near @a1, f_key
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= outp then
				a0 = 70
				invoke fail_code
			end
			a0 := outp
			addr.near @a1, exp_val
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 71
				invoke fail_code
			end

			// 72. "--key=\"hello world\"" in cmdline_find_flag -> "hello world"
			addr.near @a0, cmd_eq_quoted
			addr.near @a1, f_key
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= outp then
				a0 = 72
				invoke fail_code
			end
			a0 := outp
			addr.near @a1, exp_hello_world
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 73
				invoke fail_code
			end

			// 74. "--" stops cmdline_find_flag: "app --ok -- --after --k=v" -> "--k" returns 0
			addr.near @a0, cmd_dd
			addr.near @a1, f_k
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= 0 then
				a0 = 74
				invoke fail_code
			end

			// 75. Tab/CR/LF whitespace boundaries: "app\t--key\r\nval" -> "val"
			addr.near @a0, cmd_crlf
			addr.near @a1, f_key
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= outp then
				a0 = 75
				invoke fail_code
			end
			a0 := outp
			addr.near @a1, exp_val
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 76
				invoke fail_code
			end

			// 77. Buffer truncation: out_cap == 4 on "hello world" -> "hel"
			addr.near @a0, cmd_eq_quoted
			addr.near @a1, f_key
			a2 := outp
			a3 = 4
			invoke cli.cmdline_find_flag
			if res ~= outp then
				a0 = 77
				invoke fail_code
			end
			a0 := outp
			addr.near @a1, exp_hel
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 78
				invoke fail_code
			end

			// 79. Null & small cap guards for cmdline_find_flag
			addr.near @a0, cmd_eq
			addr.near @a1, f_key
			a2 := outp
			a3 = 1
			invoke cli.cmdline_find_flag
			if res ~= 0 then
				a0 = 79
				invoke fail_code
			end

			addr.near @a0, cmd_eq
			addr.near @a1, f_key
			a2 = 0
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= 0 then
				a0 = 80
				invoke fail_code
			end

			a0 = 0
			addr.near @a1, f_key
			a2 := outp
			a3 = 128
			invoke cli.cmdline_find_flag
			if res ~= 0 then
				a0 = 81
				invoke fail_code
			end

			// =================================================================
			// F. env_get tests
			// =================================================================

			// 85. env_get finds HOME and skips HOMEDIR
			addr.near @a0, test_envp
			addr.near @a1, s_env_home
			invoke cli.env_get
			if res == 0 then
				a0 = 85
				invoke fail_code
			end
			a0 := res
			addr.near @a1, s_env_home_val
			invoke str_lib.eq
			if res ~= 1 then
				a0 = 86
				invoke fail_code
			end

			// 87. env_get missing & null guards
			addr.near @a0, test_envp
			addr.near @a1, s_env_missing
			invoke cli.env_get
			if res ~= 0 then
				a0 = 87
				invoke fail_code
			end

			a0 = 0
			addr.near @a1, s_env_home
			invoke cli.env_get
			if res ~= 0 then
				a0 = 88
				invoke fail_code
			end

			// All checks passed!
			a0 = 0
			sys_trap sys.SYS_EXIT
		end
		ret
	end

emit cli.text
emit str_lib.text

align 8
argv_main:
	qword s_prog, f_v, f_no_verbose, s_out_dir_eq, f_out, v_abin, s_mode_eq, s_dd, f_after, s_k_eq, 0

argv_pos:
	qword s_prog, f_v, f_no_verbose, s_in_txt, s_mode_eq, s_out_txt, s_dd, s_literal, f_after, s_dd, 0

test_envp:
	qword s_env_e1, s_env_e2, 0

s_prog:          byte "prog", 0
f_v:             byte "-v", 0
f_no_verbose:    byte "--no-verbose", 0
f_short_verbose: byte "-verbose", 0
s_out_dir_eq:    byte "--out-dir=nope", 0
f_out:           byte "--out", 0
v_abin:          byte "a.bin", 0
s_mode_eq:       byte "--mode=fast", 0
f_mode:          byte "--mode", 0
v_fast:          byte "fast", 0
s_dd:            byte "--", 0
f_after:         byte "--after", 0
s_k_eq:          byte "--k=v", 0
f_k:             byte "--k", 0
s_empty:         byte 0
s_in_txt:        byte "in.txt", 0
s_out_txt:       byte "out.txt", 0
s_literal:       byte "-literal", 0

f_delete:        byte "--delete", 0
f_msg:           byte "--msg", 0
f_ok:            byte "--ok", 0
f_key:           byte "--key", 0
f_ke:            byte "--ke", 0
f_dll:           byte "--dll", 0

cmd_no_verbose:     byte "app --no-verbose", 0
cmd_no_verbose_val: byte "app --no-verbose val", 0
cmd_quoted_del:     byte "app --msg \"do not --delete\"", 0
cmd_quoted_del_ok:  byte "app --msg \"do not --delete\" --ok yes", 0
cmd_escaped_quote:  byte "app --msg \"say \\\"--delete\\\" ok\" --ok", 0
cmd_dd:             byte "app --ok -- --after --k=v", 0
cmd_eq:             byte "app --key=val", 0
cmd_eq_quoted:      byte "app --key=\"hello world\"", 0
cmd_quoted_flag:    byte "app \"--ok\"", 0
cmd_unescape:       byte "app --msg \"say \\\"hi\\\" and \\\\ slash\"", 0
cmd_winpath:        byte "app --dll \"C:\\Program Files\\app.dll\"", 0
cmd_crlf:           byte "app", 9, "--key", 13, 10, "val", 0

exp_do_not_del:  byte "do not --delete", 0
exp_yes:         byte "yes", 0
exp_unescape:    byte "say \"hi\" and \\ slash", 0
exp_winpath:     byte "C:\\Program Files\\app.dll", 0
exp_val:         byte "val", 0
exp_hello_world: byte "hello world", 0
exp_hel:         byte "hel", 0

s_env_e1:       byte "HOMEDIR=/wrong", 0
s_env_e2:       byte "HOME=/home/test", 0
s_env_home:     byte "HOME", 0
s_env_home_val: byte "/home/test", 0
s_env_missing:  byte "MISSING", 0

text_end:
align 0x1000
mem_end:
EOF

./sapphire check --target sysv_x64,aapcs64 --contracts "$TMP/test_cli_runtime.asm"

./sapphire build --target sysv_x64 "$TMP/test_cli_runtime.asm" -o "$TMP/test_cli_x64"
chmod +x "$TMP/test_cli_x64"
run_x64 "$TMP/test_cli_x64"
echo "PASS: sysv_x64 native runtime passed all std/cli.hydro checks!"

./sapphire build --target aapcs64 "$TMP/test_cli_runtime.asm" -o "$TMP/test_cli_a64"
chmod +x "$TMP/test_cli_a64"
run_a64 "$TMP/test_cli_a64"
echo "PASS: aapcs64 (qemu-aarch64) runtime passed all std/cli.hydro checks!"

echo "ALL std/cli.hydro TESTS PASSED!"
