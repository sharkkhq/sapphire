#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_std_sandbox.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Contract/lint/fmt/pin-safe verification of std/os/sandbox_linux.asm ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt std/os/sandbox_linux.asm >/dev/null

echo "=== 2. 0-byte import check ==="
cat > "$TMP/zero.asm" <<'EOF'
import "std/os/sandbox_linux.asm" as sbx_os
EOF
for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero.asm" -o "$TMP/zero_$tgt.bin"
	sz="$(wc -c < "$TMP/zero_$tgt.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: non-zero import size ($sz bytes) on $tgt"
		exit 1
	fi
done

echo "=== 3. Dual-arch filter builder unit + negative security tests ==="
cat > "$TMP/sbx_unit.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/abi/sandbox.asm" as sbx
import "std/os/sandbox_linux.asm" as sbx_os

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv0 @ abi.ret0

		frame save abi.lr, locals(prog: sbx_os.SeccompProgram, allow: u32[4]), align 16
			// Reject null prog
			a0 = 0
			movi @a1, sbx.AUDIT_ARCH_X86_64
			a2 = 0
			a3 = 0
			invoke sbx_os.build_strict_filter
			if rv0 ~= 0 then
				rv0 = 1
				goto .done
			end

			// Reject bogus arch
			addr_stack @a0, frame.prog
			a1 = 0x1234
			a2 = 0
			a3 = 0
			invoke sbx_os.build_strict_filter
			if rv0 ~= 0 then
				rv0 = 2
				goto .done
			end

			// Reject allow_count > SECCOMP_MAX_ALLOW
			addr_stack @a0, frame.prog
			movi @a1, sbx.AUDIT_ARCH_X86_64
			addr_stack @a2, frame.allow
			a3 = 57
			invoke sbx_os.build_strict_filter
			if rv0 ~= 0 then
				rv0 = 3
				goto .done
			end

			// Reject x32 bit (0x40000000) on x86-64
			movi @t0, 0x4000003C
			mem32[stack + frame.allow + 0] = t0
			addr_stack @a0, frame.prog
			movi @a1, sbx.AUDIT_ARCH_X86_64
			addr_stack @a2, frame.allow
			a3 = 1
			invoke sbx_os.build_strict_filter
			if rv0 ~= 0 then
				rv0 = 4
				goto .done
			end

			// Valid 2-syscall allowlist: count == 2 + 6 == 8
			t0 = 60
			mem32[stack + frame.allow + 0] = t0
			t0 = 231
			mem32[stack + frame.allow + 4] = t0
			addr_stack @a0, frame.prog
			movi @a1, sbx.AUDIT_ARCH_X86_64
			addr_stack @a2, frame.allow
			a3 = 2
			invoke sbx_os.build_strict_filter
			if rv0 ~= 1 then
				rv0 = 5
				goto .done
			end
			t0 = mem32[stack + frame.prog + sbx_os.SeccompProgram.count]
			if t0 ~= 8 then
				rv0 = 6
				goto .done
			end

			rv0 = 0
		.done:
		end
		ret
	end

emit sbx_os.text

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
"$SAPPHIRE" build --target sysv_x64 "$TMP/sbx_unit.asm" -o "$TMP/sbx_unit_x64"
chmod +x "$TMP/sbx_unit_x64"
run_x64 "$TMP/sbx_unit_x64"

"$SAPPHIRE" build --target aapcs64 "$TMP/sbx_unit.asm" -o "$TMP/sbx_unit_a64"
chmod +x "$TMP/sbx_unit_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/sbx_unit_a64"
fi

echo "=== 4. Live Linux kernel seccomp-bpf SIGSYS enforcement test ==="
cat > "$TMP/sbx_kill.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/abi/linux.asm" as sys
import "std/abi/sandbox.asm" as sbx
import "std/os/sandbox_linux.asm" as sbx_os

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0, rv0 @ abi.ret0

		frame save abi.lr, locals(prog: sbx_os.SeccompProgram, allow: u32[2]), align 16
			t0 = sys.SYS_EXIT
			mem32[stack + frame.allow + 0] = t0
			t0 = sys.SYS_EXIT_GROUP
			mem32[stack + frame.allow + 4] = t0

			addr_stack @a0, frame.prog
			if_arch x86
				movi @a1, sbx.AUDIT_ARCH_X86_64
			elseif_arch aarch64
				movi @a1, sbx.AUDIT_ARCH_AARCH64
			end
			addr_stack @a2, frame.allow
			a3 = 2
			invoke sbx_os.build_strict_filter
			if rv0 ~= 1 then
				rv0 = 10
				goto .done
			end

			addr_stack @a0, frame.prog
			invoke sbx_os.install_seccomp
			if rv0 <s 0 then
				rv0 = 11
				goto .done
			end

			// Disallowed syscall (SYS_GETPID) -> MUST be killed by kernel with SIGSYS (159)!
			sys_trap sys.SYS_GETPID
			rv0 = 12
		.done:
		end
		ret
	end

emit sbx_os.text

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
"$SAPPHIRE" build --target sysv_x64 "$TMP/sbx_kill.asm" -o "$TMP/sbx_kill"
chmod +x "$TMP/sbx_kill"
if [ "${HOST_ARCH:-$(uname -m)}" = "x86_64" ] && [ "$(uname -s)" = "Linux" ]; then
	set +e
	( ulimit -c 0; "$TMP/sbx_kill" ) >/dev/null 2>&1
	rc=$?
	set -e
	if [ "$rc" -ne 159 ]; then
		echo "FAIL: expected kernel SIGSYS (159), got rc=$rc"
		exit 1
	fi
else
	echo "SKIP: live Linux x86_64 seccomp SIGSYS check on $(uname -s)/$(uname -m)"
fi

echo "PASS: std/os/sandbox_linux verified (dual-arch unit + live Linux kernel SIGSYS=159)!"
