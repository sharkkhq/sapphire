#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_std_checked_296.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

"$SAPPHIRE" check --profile stdlib --target sysv_x64,aapcs64 std/math/ops.hydro
"$SAPPHIRE" check --profile stdlib --target sysv_x64,aapcs64 std/enc/varint.hydro

cat > "$TMP/runtime.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/math/ops.hydro" as math
import "std/enc/bitstream.hydro" as bs
import "std/enc/varint.hydro" as vi
org 0x400000
ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end-ehdr, rw_off=rw_start-ehdr, rw_vaddr=rw_start, rw_filesz=file_end-rw_start, rw_memsz=mem_end-rw_start)
emit math.text
emit bs.text
emit vi.text
contract exit_code
	inputs abi.arg0
	clobbers abi.syscall_clobbers
	noreturn
end
exit_code:
	do
		let code @ abi.arg0
		if_arch aarch64
			mov x8, linux.SYS_EXIT_GROUP
			svc 0
		elseif_arch x86
			mov eax, linux.SYS_EXIT_GROUP
			syscall
		end
	end
contract fail
	inputs abi.arg0
	clobbers abi.volatile_gp, abi.syscall_clobbers
	noreturn
end
fail:
	do
		invoke exit_code
	end
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, p @ abi.s0
		frame save abi.lr, abi.s0, align 16
			movi @a0, 16777216
			invoke math.u64_to_f32_checked
			if r1 ~= 1 then
				a0 = 1
				invoke fail
			end
			movi @a0, 16777218
			invoke math.u64_to_f32_checked
			if r1 ~= 1 then
				a0 = 2
				invoke fail
			end
			movi @a0, 16777219
			invoke math.u64_to_f32_checked
			if r1 ~= 0 then
				a0 = 3
				invoke fail
			end
			movi @a0, 0x3fc00000
			invoke math.f32_to_i64_checked
			if r1 ~= 0 then
				a0 = 4
				invoke fail
			end
			movi @a0, 0x7fc00000
			invoke math.f32_to_i64_checked
			if r1 ~= 0 then
				a0 = 5
				invoke fail
			end
			movi @a0, 0x7f800000
			invoke math.f32_to_u64_checked
			if r1 ~= 0 then
				a0 = 6
				invoke fail
			end
			movi @a0, 0xc320000000000000
			invoke math.f64_to_i64_checked
			movi @p, -2251799813685248
			if r0 ~= p then
				a0 = 7
				invoke fail
			end
			if r1 ~= 1 then
				a0 = 8
				invoke fail
			end
			movi @a0, 0xffffffffffffffff
			invoke math.u64_to_f64_checked
			if r1 ~= 0 then
				a0 = 9
				invoke fail
			end

			addr.near @p, payload
			a0 := p
			a1 = 3
			addr.near @a2, outbuf
			a3 = 8
			invoke vi.uleb128_prefixed_write
			if r0 ~= 4 then
				a0 = 20
				invoke fail
			end
			if r1 ~= 1 then
				a0 = 21
				invoke fail
			end
			addr.near @p, outbuf
			a3 = mem8[p]
			if a3 ~= 3 then
				a0 = 22
				invoke fail
			end
			a3 = mem8[p + 1]
			if a3 ~= 0x61 then
				a0 = 23
				invoke fail
			end
			a0 := p
			a1 = 4
			invoke vi.uleb128_prefixed_read
			if r0 ~= 3 then
				a0 = 24
				invoke fail
			end
			if r1 ~= 1 then
				a0 = 25
				invoke fail
			end
			a0 := p
			a1 = 3
			invoke vi.uleb128_prefixed_read
			if r0 ~= 0 then
				a0 = 26
				invoke fail
			end
			if r1 ~= 0 then
				a0 = 27
				invoke fail
			end
			a0 := p
			a1 = 3
			addr.near @a2, outbuf
			a3 = 3
			invoke vi.uleb128_prefixed_write
			if r0 ~= 0 then
				a0 = 28
				invoke fail
			end
			if r1 ~= 0 then
				a0 = 29
				invoke fail
			end
			addr.near @p, outbuf
			a3 = mem8[p]
			if a3 ~= 3 then
				a0 = 30
				invoke fail
			end

			// Capacity failure is atomic even for an overlapping destination.
			addr.near @p, overlap
			a0 := p
			a1 = 3
			a2 := p
			a3 = 3
			invoke vi.uleb128_prefixed_write
			if r0 ~= 0 then
				a0 = 40
				invoke fail
			end
			if r1 ~= 0 then
				a0 = 41
				invoke fail
			end
			a3 = mem8[p]
			if a3 ~= 0x61 then
				a0 = 42
				invoke fail
			end

			// In-place: source and destination begin at the same address.
			addr.near @p, overlap
			a0 := p
			a1 = 3
			a2 := p
			a3 = 8
			invoke vi.uleb128_prefixed_write
			if r0 ~= 4 then
				a0 = 31
				invoke fail
			end
			if r1 ~= 1 then
				a0 = 32
				invoke fail
			end
			a3 = mem8[p]
			if a3 ~= 3 then
				a0 = 33
				invoke fail
			end
			a3 = mem8[p + 1]
			if a3 ~= 0x61 then
				a0 = 34
				invoke fail
			end
			a3 = mem8[p + 3]
			if a3 ~= 0x63 then
				a0 = 35
				invoke fail
			end

			// Destination starts one byte after source; backward payload copy is required.
			addr.near @p, overlap_plus
			a0 := p
			a1 = 3
			a3 := p
			a3 += 1
			a2 := a3
			a3 = 8
			invoke vi.uleb128_prefixed_write
			if r0 ~= 4 then
				a0 = 36
				invoke fail
			end
			if r1 ~= 1 then
				a0 = 37
				invoke fail
			end
			a3 := p
			a3 += 1
			a0 = mem8[a3]
			if a0 ~= 3 then
				a0 = 38
				invoke fail
			end
			a3 += 1
			a0 = mem8[a3]
			if a0 ~= 0x61 then
				a0 = 39
				invoke fail
			end
			// Shift the same payload back one byte; backward copy would repeat 'c'.
			a0 := p
			a0 += 2
			a1 = 3
			a2 := p
			a3 = 4
			invoke vi.uleb128_prefixed_write
			a3 = mem8[p + 1]
			if a3 ~= 0x61 then
				a0 = 40
				invoke fail
			end
		end
		a0 = 0
		invoke exit_code
	end
payload:
	byte 0x61, 0x62, 0x63
align 4096
text_end:
rw_start:
outbuf:
	fill 8, 0
overlap:
	byte 0x61, 0x62, 0x63
	fill 5, 0
overlap_plus:
	byte 0x61, 0x62, 0x63
	fill 6, 0
file_end:
mem_end:
EOF

for target in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$target" "$TMP/runtime.asm" -o "$TMP/test_$target"
	chmod +x "$TMP/test_$target"
	echo "runtime $target"
	if [ "$target" = sysv_x64 ]; then run_x64 "$TMP/test_$target"; else run_a64 "$TMP/test_$target"; fi
done
echo "checked conversions and prefixes: x86/AArch64 passed"
