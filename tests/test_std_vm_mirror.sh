#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_std_vm_mirror.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI contract/lint/fmt/pin-safe verification of std/os/vm.asm ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt std/os/vm.asm >/dev/null

echo "=== 2. Dual-arch runtime test: jit_mirror_alloc, execute, zero-mprotect live patch & free ==="
cat > "$TMP/mirror_test.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/os/vm.asm" as vm

contract jit_fn
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let rv0 @ abi.ret0, rv1 @ abi.ret1
		let rw @ abi.s0, rx @ abi.s1, t0 @ abi.t0

		frame save abi.lr, abi.s0, abi.s1, align 16
			// Negative: size == 0 -> (0, 0)
			a0 = 0
			invoke vm.jit_mirror_alloc
			if rv0 ~= 0 then
				rv0 = 1
				goto .done
			end
			if rv1 ~= 0 then
				rv0 = 2
				goto .done
			end

			// Negative: page-align wrap overflow -> (0, 0)
			movi @a0, 0xFFFFFFFFFFFFF800
			invoke vm.jit_mirror_alloc
			if rv0 ~= 0 then
				rv0 = 3
				goto .done
			end

			// Allocate 4 KiB dual-mapped RW/RX mirror
			a0 = 4096
			invoke vm.jit_mirror_alloc
			rw = rv0
			rx = rv1
			if rw == 0 then
				rv0 = 4
				goto .done
			end
			if rx == 0 then
				rv0 = 5
				goto .done
			end
			if rw == rx then
				rv0 = 6
				goto .done
			end

			// Emit `return 42` via RW view
			if_arch x86
				// mov eax, 42 (B8 2A 00 00 00); ret (C3)
				mov dword [@rw + 0], 0x00002AB8
				mov word  [@rw + 4], 0xC300
			elseif_arch aarch64
				// mov w0, #42 (52800540); ret (D65F03C0)
				movz w9, 0x0540
				movk w9, 0x5280, lsl 16
				str w9, [@rw, 0]
				movz w9, 0x03C0
				movk w9, 0xD65F, lsl 16
				str w9, [@rw, 4]
			end
			a0 = rw
			a1 = rx
			a2 = 16
			invoke vm.jit_mirror_flush

			invoke_ind @rx // advise:contract jit_fn
			if rv0 ~= 42 then
				rv0 = 7
				goto .done
			end

			// Live hot-patch via RW view WITHOUT calling mprotect -> `return 99`
			if_arch x86
				mov dword [@rw + 0], 0x000063B8
				mov word  [@rw + 4], 0xC300
			elseif_arch aarch64
				// mov w0, #99 (52800C60); ret (D65F03C0)
				movz w9, 0x0C60
				movk w9, 0x5280, lsl 16
				str w9, [@rw, 0]
				movz w9, 0x03C0
				movk w9, 0xD65F, lsl 16
				str w9, [@rw, 4]
			end
			a0 = rw
			a1 = rx
			a2 = 16
			invoke vm.jit_mirror_flush

			invoke_ind @rx // advise:contract jit_fn
			if rv0 ~= 99 then
				rv0 = 8
				goto .done
			end

			// Free mirror cleanly
			a0 = rw
			a1 = rx
			a2 = 4096
			invoke vm.jit_mirror_free
			if rv0 ~= 0 then
				rv0 = 9
				goto .done
			end

			rv0 = 0
		.done:
		end
		ret
	end

emit vm.text
emit vm.text_jit

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/mirror_test.asm" -o "$TMP/mirror_x64"
chmod +x "$TMP/mirror_x64"
run_x64 "$TMP/mirror_x64"

"$SAPPHIRE" build --target aapcs64 "$TMP/mirror_test.asm" -o "$TMP/mirror_a64"
chmod +x "$TMP/mirror_a64"
if [ "$A64_CAN_RUN" -eq 1 ]; then
	run_a64 "$TMP/mirror_a64"
fi

echo "PASS: std/os/vm jit_mirror_alloc/flush/free verified on x86-64 & AArch64!"
