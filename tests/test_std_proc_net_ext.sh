#!/usr/bin/env bash
# Verification suite for Issue #155:
#   - std/os/proc.asm (`spawn_io`: stdin pipe + stderr capture/merge across all 6 ABIs)
#   - std/os/net.asm (100% self-contained `emit net.text` across all 6 ABIs + 0-byte `dns_text` compat stub)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
HYDRO="$(realpath "${HYDRO:-$ROOT/hydro}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_proc_net_ext.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_proc_net_ext.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee & Legacy dns_text Stub (All 6 ABIs) ==="
cat > "$TMP/imp_only.asm" <<'EOF'
import "std/os/proc.asm" as proc
import "std/os/net.asm" as net

assert proc.SpawnIoOpts.SIZE == 72
assert proc.SPAWN_IO_MERGE_STDERR == 1
assert net.IPPROTO_TCP == 6
assert net.TCP_NODELAY == 1
EOF

for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_only.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done

cat > "$TMP/dns_stub.asm" <<'EOF'
import "std/os/net.asm" as net
emit net.dns_text
EOF
for target in darwin_a64 darwin_x64; do
	"$SAPPHIRE" build --target "$target" "$TMP/dns_stub.asm" -o "$TMP/dns_stub_${target}.bin"
	sz=$(wc -c < "$TMP/dns_stub_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: legacy net.dns_text stub emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across all 6 ABIs & 0-byte legacy dns_text stub on Darwin."

echo "=== 2. Direct --contracts --lint --fmt --pin-safe Across All 6 ABIs ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/proc.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/linux_proc.asm"
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/darwin_proc.asm"
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/win32_proc.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net_linux.asm"
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net_darwin.asm"
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net_win32.asm"
echo "PASS: All 8 modules passed direct --contracts --lint --fmt --pin-safe with 0 findings."

echo "=== 3. Self-Contained emit net.text & emit proc.text Across All 6 ABIs ==="
cat > "$TMP/standalone_net.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, darwin_x64:r15, win64_x64:r15, win64_a64:x28
import "std/os/net.asm" as net
org 0x400000
emit net.text
if_abi win64
	emit net.iat
	emit net.idt
	emit net.rdata
end
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts "$TMP/standalone_net.asm" > "$TMP/standalone_net.out"
grep -E '^# (target:|check summary:)' "$TMP/standalone_net.out"
for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/standalone_net.asm" -o "$TMP/standalone_net_${target}.bin"
done

cat > "$TMP/standalone_proc.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, darwin_x64:r15, win64_x64:r15, win64_a64:x28
import "std/os/proc.asm" as proc
org 0x400000
emit proc.text
if_abi win64
	emit proc.iat
	emit proc.idt
	emit proc.rdata
end
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts "$TMP/standalone_proc.asm" > "$TMP/standalone_proc.out"
grep -E '^# (target:|check summary:)' "$TMP/standalone_proc.out"
for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/standalone_proc.asm" -o "$TMP/standalone_proc_${target}.bin"
done

# Backwards-compat check: co-emitting linux.text + http.text + dns.text + net.text still works!
cat > "$TMP/coemit_linux.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28
import "std/os/linux.asm" as linux
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/net.asm" as net
org 0x400000
emit linux.text
emit linux.ipc
emit linux.net
emit http.text
emit dns.text
emit net.text
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/coemit_linux.asm" > "$TMP/coemit_linux.out"
grep -E '^# (target:|check summary:)' "$TMP/coemit_linux.out"
echo "PASS: Self-contained net.text & proc.text + co-emit backwards compat proven across all 6 ABIs."

echo "=== 4. Hydro FFI Check Importing std/os/proc.asm & std/os/net.asm ==="
cat > "$TMP/proc_net_ffi.hydro" <<'EOF'
import "std/os/proc.asm" as proc
import "std/os/net.asm" as net

region text
	export function check_ffi(exe: *const u8, argv: *const u64, envp: *const u64, opts: *proc.SpawnIoOpts, host: *const u8): i64
		local r0: i64 = proc.spawn_io(exe, argv, envp, opts)
		if r0 < 0 then
			return r0
		end
		local ip: i64 = net.resolve_ipv4(host)
		return ip
	end
end
EOF
"$HYDRO" check "$TMP/proc_net_ffi.hydro"
echo "PASS: ./hydro check passed for std/os/proc.asm & std/os/net.asm FFI."

echo "=== 5. Dual-Arch Live Runtime Test of proc.spawn_io (sysv_x64 + aapcs64) ==="
cat > "$TMP/rt_spawn_io.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/os/proc.asm" as proc
import "std/os/net.asm" as net

pin rt @ sysv_x64:r15, aapcs64:x28

BASE = 0x400000
org BASE

emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

contract _start
	inputs    none
	outputs   none
	clobbers  abi.volatile_gp, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.lr, flags
	stack_max 5120
	noreturn
end

_s_cat:     byte "/bin/cat", 0
_s_true:    byte "/bin/true", 0
_s_sh:      byte "/bin/sh", 0
_s_dash_c:  byte "-c", 0
_s_cmd:     byte "echo OUT; echo ERR >&2; exit 7", 0
_s_stdin:   byte "hello from stdin", 10
_s_expect_out: byte "OUT", 10
_s_expect_err: byte "ERR", 10
_s_localhost:  byte "127.0.0.1", 0
align 16

emit proc.text
emit net.text

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let i @ abi.s0, p @ abi.s1, q @ abi.s2

		frame locals(opts: proc.SpawnIoOpts, argv: u64[4], envp: u64[1], err_buf: u8[256]), align 16
			t0 = 0
			mem64[stack + frame.envp] = t0

			// ---- Test 0: Smoke-test self-contained net.resolve_ipv4("127.0.0.1") == 0x0100007f ----
			addr.near @a0, _s_localhost
			invoke net.resolve_ipv4
			movi @t0, 0x0100007f
			if rv ~= t0 then
				a0 = 1
				invoke proc.exit
			end

			// ---- Test 1: Pipe "hello from stdin\n" to /bin/cat ----
			addr.near @t0, _s_cat
			mem64[stack + frame.argv + 0] = t0
			t0 = 0
			mem64[stack + frame.argv + 8] = t0

			addr.near @t0, _s_stdin
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_ptr] = t0
			t0 = 17
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_len] = t0
			addr.near @t0, _bss_out_buf
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_buf] = t0
			t0 = 256
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_cap] = t0
			t0 = 0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_buf] = t0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_cap] = t0
			mem32[stack + frame.opts + proc.SpawnIoOpts.flags] = t0:32

			addr.near @a0, _s_cat
			addr_stack @a1, frame.argv
			addr_stack @a2, frame.envp
			addr_stack @a3, frame.opts
			invoke proc.spawn_io
			if rv ~= 0 then
				a0 = 10
				invoke proc.exit
			end
			t0 = mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_len]
			if t0 ~= 17 then
				a0 = 11
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.opts + proc.SpawnIoOpts.exit_code]
			if t0:32 ~= 0 then
				a0 = 12
				invoke proc.exit
			end
			addr.near @p, _bss_out_buf
			addr.near @q, _s_stdin
			i = 0
			while i <u 17 do
				t0:32 = mem8[p + i]
				t1:32 = mem8[q + i]
				if t0:32 ~= t1:32 then
					a0 = 13
					invoke proc.exit
				end
				i += 1
			end

			// ---- Test 2: /bin/sh -c 'echo OUT; echo ERR >&2; exit 7' (separate stdout & stderr) ----
			addr.near @t0, _s_sh
			mem64[stack + frame.argv + 0] = t0
			addr.near @t0, _s_dash_c
			mem64[stack + frame.argv + 8] = t0
			addr.near @t0, _s_cmd
			mem64[stack + frame.argv + 16] = t0
			t0 = 0
			mem64[stack + frame.argv + 24] = t0

			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_ptr] = t0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_len] = t0
			addr.near @t0, _bss_out_buf
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_buf] = t0
			t0 = 256
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_cap] = t0
			addr_stack @t0, frame.err_buf
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_buf] = t0
			t0 = 256
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_cap] = t0
			t0 = 0
			mem32[stack + frame.opts + proc.SpawnIoOpts.flags] = t0:32

			addr.near @a0, _s_sh
			addr_stack @a1, frame.argv
			addr_stack @a2, frame.envp
			addr_stack @a3, frame.opts
			invoke proc.spawn_io
			if rv ~= 0 then
				a0 = 20
				invoke proc.exit
			end
			t0 = mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_len]
			if t0 ~= 4 then
				a0 = 21
				invoke proc.exit
			end
			t0 = mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_len]
			if t0 ~= 4 then
				a0 = 22
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.opts + proc.SpawnIoOpts.exit_code]
			if t0:32 ~= 7 then
				a0 = 23
				invoke proc.exit
			end
			addr.near @p, _bss_out_buf
			addr.near @q, _s_expect_out
			i = 0
			while i <u 4 do
				t0:32 = mem8[p + i]
				t1:32 = mem8[q + i]
				if t0:32 ~= t1:32 then
					a0 = 24
					invoke proc.exit
				end
				i += 1
			end
			addr_stack @p, frame.err_buf
			addr.near @q, _s_expect_err
			i = 0
			while i <u 4 do
				t0:32 = mem8[p + i]
				t1:32 = mem8[q + i]
				if t0:32 ~= t1:32 then
					a0 = 25
					invoke proc.exit
				end
				i += 1
			end

			// ---- Test 3: Same command with SPAWN_IO_MERGE_STDERR ----
			t0 = proc.SPAWN_IO_MERGE_STDERR
			mem32[stack + frame.opts + proc.SpawnIoOpts.flags] = t0:32

			addr.near @a0, _s_sh
			addr_stack @a1, frame.argv
			addr_stack @a2, frame.envp
			addr_stack @a3, frame.opts
			invoke proc.spawn_io
			if rv ~= 0 then
				a0 = 30
				invoke proc.exit
			end
			t0 = mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_len]
			if t0 ~= 8 then
				a0 = 31
				invoke proc.exit
			end
			t0 = mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_len]
			if t0 ~= 0 then
				a0 = 32
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.opts + proc.SpawnIoOpts.exit_code]
			if t0:32 ~= 7 then
				a0 = 33
				invoke proc.exit
			end
			// Verify "OUT\n" and "ERR\n" are both present in the 8 merged bytes
			addr.near @p, _bss_out_buf
			t0:32 = mem32[p + 0]
			t1:32 = mem32[p + 4]
			// "OUT\n" LE = 0x0a54554f, "ERR\n" LE = 0x0a525245
			movi @a0, 0x0a54554f
			movi @a1, 0x0a525245
			if t0:32 == a0:32 then
				if t1:32 ~= a1:32 then
					a0 = 34
					invoke proc.exit
				end
			elseif t0:32 == a1:32 then
				if t1:32 ~= a0:32 then
					a0 = 35
					invoke proc.exit
				end
			else
				a0 = 36
				invoke proc.exit
			end

			// ---- Test 4: 70000-byte stdin (> 64 KiB Linux pipe buffer!) piped through /bin/cat without deadlock ----
			addr.near @p, _bss_big_in
			i = 0
			t0 = 'A'
			movi @t1, 70000
			while i <u t1 do
				mem8[p + i] = t0:32
				i += 1
			end
			addr.near @t0, _s_cat
			mem64[stack + frame.argv + 0] = t0
			t0 = 0
			mem64[stack + frame.argv + 8] = t0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_ptr] = p
			movi @t0, 70000
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_len] = t0
			addr.near @q, _bss_out_buf
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_buf] = q
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_cap] = t0
			t0 = 0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_buf] = t0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_cap] = t0
			mem32[stack + frame.opts + proc.SpawnIoOpts.flags] = t0:32

			addr.near @a0, _s_cat
			addr_stack @a1, frame.argv
			addr_stack @a2, frame.envp
			addr_stack @a3, frame.opts
			invoke proc.spawn_io
			if rv ~= 0 then
				a0 = 40
				invoke proc.exit
			end
			t0 = mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_len]
			movi @t1, 70000
			if t0 ~= t1 then
				a0 = 41
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.opts + proc.SpawnIoOpts.exit_code]
			if t0:32 ~= 0 then
				a0 = 42
				invoke proc.exit
			end
			t0:32 = mem8[q + 0]
			if t0:32 ~= 'A' then
				a0 = 43
				invoke proc.exit
			end
			movi @t1, 69999
			t0:32 = mem8[q + t1]
			if t0:32 ~= 'A' then
				a0 = 44
				invoke proc.exit
			end

			// ---- Test 5: Early child exit SIGPIPE test (/bin/true with 70000-byte stdin) ----
			addr.near @t0, _s_true
			mem64[stack + frame.argv + 0] = t0
			t0 = 0
			mem64[stack + frame.argv + 8] = t0
			addr.near @p, _bss_big_in
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_ptr] = p
			movi @t0, 70000
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_len] = t0
			addr.near @q, _bss_out_buf
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_buf] = q
			t0 = 64
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_cap] = t0
			t0 = 0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_buf] = t0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_cap] = t0
			mem32[stack + frame.opts + proc.SpawnIoOpts.flags] = t0:32

			addr.near @a0, _s_true
			addr_stack @a1, frame.argv
			addr_stack @a2, frame.envp
			addr_stack @a3, frame.opts
			invoke proc.spawn_io
			if rv ~= 0 then
				a0 = 50
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.opts + proc.SpawnIoOpts.exit_code]
			if t0:32 ~= 0 then
				a0 = 51
				invoke proc.exit
			end

			// ---- Test 6: Excess output drain test (/bin/cat with 70000-byte stdin, stdout_cap = 4) ----
			addr.near @t0, _s_cat
			mem64[stack + frame.argv + 0] = t0
			t0 = 0
			mem64[stack + frame.argv + 8] = t0
			addr.near @p, _bss_big_in
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_ptr] = p
			movi @t0, 70000
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdin_len] = t0
			addr.near @q, _bss_out_buf
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_buf] = q
			t0 = 4
			mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_cap] = t0
			t0 = 0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_buf] = t0
			mem64[stack + frame.opts + proc.SpawnIoOpts.stderr_cap] = t0
			mem32[stack + frame.opts + proc.SpawnIoOpts.flags] = t0:32

			addr.near @a0, _s_cat
			addr_stack @a1, frame.argv
			addr_stack @a2, frame.envp
			addr_stack @a3, frame.opts
			invoke proc.spawn_io
			if rv ~= 0 then
				a0 = 60
				invoke proc.exit
			end
			t0 = mem64[stack + frame.opts + proc.SpawnIoOpts.stdout_len]
			if t0 ~= 4 then
				a0 = 61
				invoke proc.exit
			end
			t0:32 = mem32[stack + frame.opts + proc.SpawnIoOpts.exit_code]
			if t0:32 ~= 0 then
				a0 = 62
				invoke proc.exit
			end
			t0:32 = mem32[q + 0]
			movi @t1, 0x41414141                // "AAAA"
			if t0:32 ~= t1:32 then
				a0 = 63
				invoke proc.exit
			end

			// ---- Test 7: Null-pointer guard tests ----
			a0 = 0
			a1 = 0
			a2 = 0
			addr_stack @a3, frame.opts
			invoke proc.spawn_io
			if rv >=s 0 then
				a0 = 70
				invoke proc.exit
			end
			addr.near @a0, _s_true
			a1 = 0
			a2 = 0
			a3 = 0
			invoke proc.spawn_io
			if rv >=s 0 then
				a0 = 71
				invoke proc.exit
			end

			a0 = 0
			invoke proc.exit
		end
	end

_text_end:
align 0x1000
region bss, nobits
_bss_out_buf: reserve u8[70000]
_bss_big_in:  reserve u8[70000]
end
emit bss
_mem_end:
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/rt_spawn_io.asm" > "$TMP/rt_spawn_io.out"
grep -E '^# (target:|check summary:)' "$TMP/rt_spawn_io.out"

"$SAPPHIRE" build --target sysv_x64 "$TMP/rt_spawn_io.asm" -o "$TMP/rt_x64"
chmod +x "$TMP/rt_x64"
run_x64 "$TMP/rt_x64"
echo "PASS: sysv_x64 live proc.spawn_io + self-contained net.text runtime test passed (exit 0)."

"$SAPPHIRE" build --target aapcs64 "$TMP/rt_spawn_io.asm" -o "$TMP/rt_a64"
chmod +x "$TMP/rt_a64"
run_a64 "$TMP/rt_a64"
echo "PASS: aapcs64 live proc.spawn_io + self-contained net.text runtime test passed (exit 0)."

echo "=== ALL Issue #155 std/os/proc + std/os/net TESTS PASSED ==="
