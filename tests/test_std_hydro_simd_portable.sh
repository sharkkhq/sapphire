#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"
KY="$ROOT/sapphire"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/portable.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/arch/cpu.asm" as cpu
import "std/mem_simd.hydro" as memory
import "std/unicode.hydro" as unicode
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		frame save abi.lr, align 16
			addr.near @a0, buffer_a
			a1 = 0x5a
			a2 = 73
			invoke memory.set
			addr.near @a0, buffer_b
			addr.near @a1, buffer_a
			a2 = 73
			invoke memory.copy
			addr.near @a0, buffer_a
			addr.near @a1, buffer_b
			a2 = 73
			invoke memory.eq
			if r0 ~= 1 then
				r0 = 11
				goto .done
			end
			addr.near @a0, buffer_b
			a1 = 73
			a2 = 0x5a
			invoke memory.count_byte
			if r0 ~= 73 then
				r0 = 12
				goto .done
			end
			addr.near @a0, buffer_b
			a1 = 73
			a2 = 0x44
			invoke memory.find_byte
			if r1 ~= 0 then
				r0 = 13
				goto .done
			end
			if r0 ~= 0 then
				r0 = 14
				goto .done
			end
			addr.near @a0, buffer_b
			t0 = 0x7f
			mem8[a0 + 47] = t0
			addr.near @a0, buffer_b
			a1 = 73
			a2 = 0x7f
			invoke memory.find_byte
			if r1 ~= 1 then
				r0 = 15
				goto .done
			end
			if r0 ~= 47 then
				r0 = 16
				goto .done
			end
			addr.near @a0, buffer_a
			addr.near @a1, buffer_b
			a2 = 73
			invoke memory.cmp
			movi @t0, -37
			if r0 ~= t0 then
				r0 = 17
				goto .done
			end
			addr.near @a0, buffer_b
			addr.near @a1, buffer_a
			a2 = 73
			invoke memory.xor_buf
			addr.near @a0, buffer_b
			a1 = 73
			a2 = 0
			invoke memory.count_byte
			if r0 ~= 72 then
				r0 = 18
				goto .done
			end
			addr.near @a0, buffer_b
			a1 = 73
			invoke memory.zero
			addr.near @a0, buffer_b
			a1 = 73
			a2 = 0
			invoke memory.count_byte
			if r0 ~= 73 then
				r0 = 19
				goto .done
			end
			addr.near @a0, utf8_good
			a1 = 20
			invoke unicode.validate_utf8_simd
			if r0 ~= 1 then
				r0 = 21
				goto .done
			end
			addr.near @a0, utf8_bad
			a1 = 20
			invoke unicode.validate_utf8_simd
			if r0 ~= 0 then
				r0 = 22
				goto .done
			end
			addr.near @a0, utf8_good
			a1 = 0
			invoke unicode.validate_utf8_simd
			if r0 ~= 1 then
				r0 = 23
				goto .done
			end
			a0 = 65
			invoke unicode.unicode_general_category
			if r0 ~= 0 then
				r0 = 24
				goto .done
			end
			movi @a0, 0x2e2f
			invoke unicode.unicode_is_id_start
			if r0 ~= 0 then
				r0 = 25
				goto .done
			end
			a0 = 95
			invoke unicode.unicode_is_id_continue
			if r0 ~= 1 then
				r0 = 26
				goto .done
			end
			movi @a0, 0x2003
			invoke unicode.unicode_is_whitespace
			if r0 ~= 1 then
				r0 = 27
				goto .done
			end
			movi @a0, 0x1f600
			invoke unicode.unicode_is_emoji
			if r0 ~= 1 then
				r0 = 28
				goto .done
			end
			invoke avx_check
			if r0 ~= 0 then
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

if_arch x86_64
avx_check:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		frame save abi.lr, align 16
			invoke cpu.has_avx2
			if r0 ~= 0 then
				addr.near @a0, buffer_a
				a1 = 0x5a
				a2 = 73
				invoke memory.set_avx2
				addr.near @a0, buffer_b
				addr.near @a1, buffer_a
				a2 = 73
				invoke memory.copy_avx2
				addr.near @a0, buffer_a
				addr.near @a1, buffer_b
				a2 = 73
				invoke memory.eq_avx2
				if r0 ~= 1 then
					r0 = 31
					goto .done
				end
				addr.near @a0, buffer_b
				t0 = 0x7f
				mem8[a0 + 63] = t0
				addr.near @a0, buffer_b
				a1 = 73
				a2 = 0x7f
				invoke memory.find_byte_avx2
				if r1 ~= 1 then
					r0 = 32
					goto .done
				end
				if r0 ~= 63 then
					r0 = 33
					goto .done
				end
				addr.near @a0, buffer_a
				addr.near @a1, buffer_b
				a2 = 73
				invoke memory.cmp_avx2
				movi @t0, -37
				if r0 ~= t0 then
					r0 = 34
					goto .done
				end
				addr.near @a0, buffer_b
				addr.near @a1, buffer_a
				a2 = 73
				invoke memory.xor_buf_avx2
				addr.near @a0, buffer_b
				a1 = 73
				a2 = 0
				invoke memory.count_byte_avx2
				if r0 ~= 72 then
					r0 = 35
					goto .done
				end
				addr.near @a0, buffer_b
				a1 = 73
				invoke memory.zero_avx2
				addr.near @a0, buffer_b
				a1 = 73
				a2 = 0
				invoke memory.count_byte_avx2
				if r0 ~= 73 then
					r0 = 36
					goto .done
				end
				addr.near @a0, utf8_good
				a1 = 20
				invoke unicode.validate_utf8_avx2
				if r0 ~= 1 then
					r0 = 37
					goto .done
				end
				addr.near @a0, utf8_good
				a1 = 36
				invoke unicode.validate_utf8_avx2
				if r0 ~= 1 then
					r0 = 38
					goto .done
				end
				addr.near @a0, utf8_bad
				a1 = 36
				invoke unicode.validate_utf8_avx2
				if r0 ~= 0 then
					r0 = 39
					goto .done
				end
			end
			r0 = 0
		.done:
		end
		ret
	end
elseif_arch aarch64
avx_check:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
end

emit cpu.text
emit memory.text
emit unicode.rodata_props
emit unicode.text_props
emit unicode.text_simd
if_arch x86_64
	emit memory.text_avx2
	emit unicode.text_avx2
end
align 16
utf8_good: byte 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0xc2, 0x80, 0x61, 0x61, 0x61
	byte 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61
utf8_bad: byte 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x80, 0x80, 0x61, 0x61, 0x61
	byte 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x61, 0x80
align host.PAGE_SIZE
text_end:
emit host.footer
buffer_a: fill 128, 0
buffer_b: fill 128, 0
mem_end:
EOF

for target in sysv_x64 aapcs64; do
	"$KY" build --target "$target" "$TMP/portable.asm" -o "$TMP/$target"
	chmod +x "$TMP/$target"
done
if [ "$HOST_ARCH" = x86_64 ]; then "$TMP/sysv_x64"; else run_x64 "$TMP/sysv_x64"; fi
if [ "$HOST_ARCH" = aarch64 ] || [ -n "$A64_QEMU" ]; then
	run_a64 "$TMP/aapcs64"
	echo 'PASS: portable Hydro SIMD memory and UTF-8 (sysv_x64 + aapcs64)'
else
	echo 'PASS: portable Hydro SIMD memory and UTF-8 (sysv_x64; aapcs64 build only)'
fi
