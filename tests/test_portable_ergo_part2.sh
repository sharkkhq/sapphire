#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Test portable .asm ergonomics Part 2 (field[], invoke(args), portable 128-bit vector sugar) ==="

cat > "$TMP/ergo_p2.asm" <<'EOF'
import "std/host_exe.asm" as hex

struct Packet, layout=c
	tag:   u8
	delta: i8
	flags: u16
	off:   i16
	len:   u32
	bias:  i32
	ptr:   u64
	s64:   i64
	arr:   u8[4]
end

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

region text, requires=simd128, align=16

contract sub_pair
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.ret0, flags
	stack_net 0
end
sub_pair:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		r0 = a0
		r0 -= a1
		ret
	end

contract add3
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.ret0, flags
	stack_net 0
end
add3:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		r0 = a0
		r0 += a1
		r0 += a2
		ret
	end

contract tail_sub
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.ret0, flags
	stack_net 0
end
tail_sub:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		tail_invoke sub_pair(a1, a0)
	end

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pkt: Packet, va: u64[2], vb: u64[2], vc: u64[2]), align 16
			// 1. Typed struct-field loads & stores (unsigned + signed 8/16/32/64)
			addr_stack @p0, frame.pkt
			p1 = 0xAB
			field[p0 + Packet.tag] = p1
			p1 = -7
			field[p0 + Packet.delta] = p1
			p1 = 0xBEEF
			field[p0 + Packet.flags] = p1
			p1 = -1234
			field[p0 + Packet.off] = p1
			movi @p1, 0x12345678
			field[p0 + Packet.len] = p1
			p1 = -42
			field[p0 + Packet.bias] = p1
			p1 = 0x55AA
			field[p0 + Packet.ptr] = p1
			movi @p1, 0x0123456789ABCDEF
			field[p0 + Packet.s64] = p1

			p2 = field[p0 + Packet.tag]
			if p2 ~= 0xAB then
				r0 = 1
				goto .done
			end
			p2 = field[p0 + Packet.delta]
			p3 = -7
			if p2 ~= p3 then
				r0 = 2
				goto .done
			end
			p2 = field[p0 + Packet.flags]
			p3 = 0xBEEF
			if p2 ~= p3 then
				r0 = 3
				goto .done
			end
			p2 = field[p0 + Packet.off]
			p3 = -1234
			if p2 ~= p3 then
				r0 = 4
				goto .done
			end
			p2 = field[p0 + Packet.len]
			movi @p3, 0x12345678
			if p2 ~= p3 then
				r0 = 5
				goto .done
			end
			p2 = field[p0 + Packet.bias]
			p3 = -42
			if p2 ~= p3 then
				r0 = 6
				goto .done
			end
			p2 = field[p0 + Packet.ptr]
			p3 = 0x55AA
			if p2 ~= p3 then
				r0 = 7
				goto .done
			end
			p2 = field[p0 + Packet.s64]
			movi @p3, 0x0123456789ABCDEF
			if p2 ~= p3 then
				r0 = 16
				goto .done
			end

			// 2. Checked invoke(args...) including register-swap cycle & immediates & tail_invoke!
			a0 = 10
			a1 = 35
			invoke sub_pair(a1, a0)
			if r0 ~= 25 then
				r0 = 8
				goto .done
			end

			p1 = 7
			invoke add3(p1, 20, -0)
			if r0 ~= 27 then
				r0 = 17
				goto .done
			end
			invoke add3(p1, 20, -5)
			if r0 ~= 22 then
				r0 = 9
				goto .done
			end

			invoke tail_sub(10, 42)
			if r0 ~= 32 then
				r0 = 10
				goto .done
			end

			// 3. Portable 128-bit vector sugar (vsplat32, vadd32, vsub32, vstore128, vload128, vsplat8, vcmpeq8, vmovemask8)
			p0 = 10
			p1 = 3
			vsplat32(vr0, p0)
			vsplat32(vr1, p1)
			vadd32(vr2, vr0, vr1)
			addr_stack @p2, frame.vc
			vstore128(p2, vr2)
			p3 = mem32[p2]
			if p3 ~= 13 then
				r0 = 11
				goto .done
			end
			p3 = mem32[p2 + 12]
			if p3 ~= 13 then
				r0 = 12
				goto .done
			end

			vsub32(vr2, vr2, vr1)
			vstore128(p2, vr2)
			p3 = mem32[p2 + 4]
			if p3 ~= 10 then
				r0 = 13
				goto .done
			end

			// vcmpeq8 + vmovemask8: put 16 bytes with 'A' at indices 0, 5, 15
			addr_stack @p0, frame.va
			p1 = 0
			mem64[p0] = p1
			mem64[p0 + 8] = p1
			p1 = 65
			mem8[p0] = p1:32
			mem8[p0 + 5] = p1:32
			mem8[p0 + 15] = p1:32
			vload128(vr0, p0)
			vsplat8(vr1, p1)
			vcmpeq8(vr2, vr0, vr1)
			p2 = vmovemask8(vr2)
			// Expected mask: (1<<0) | (1<<5) | (1<<15) = 1 + 32 + 32768 = 32801
			p3 = 32801
			if p2 ~= p3 then
				r0 = 14
				goto .done
			end

			// vand128 / vor128 / vxor128
			vxor128(vr3, vr2, vr2)
			p2 = vmovemask8(vr3)
			if p2 ~= 0 then
				r0 = 15
				goto .done
			end

			r0 = 0
			.done:
		end
		ret
	end
end
emit text
align hex.PAGE_SIZE
text_end:
mem_end:
emit hex.footer
EOF

HOST_ABI="aapcs64"
[ "$(uname -m)" = "x86_64" ] && HOST_ABI="sysv_x64"

for opt in none safe max; do
	"$SAPPHIRE" build --no-cache -t "$HOST_ABI" --opt "$opt" "$TMP/ergo_p2.asm" -o "$TMP/ergo2_$opt"
	chmod +x "$TMP/ergo2_$opt"
	"$TMP/ergo2_$opt"
	echo "  [PASS] native $HOST_ABI --opt $opt"
done

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --no-cache -t "$abi" --opt safe "$TMP/ergo_p2.asm" -o "$TMP/ergo2_$abi"
	echo "  [PASS] cross-build $abi"
done

# Negative test 1: invoke(...) arity mismatch against contract
cat > "$TMP/neg_arity.asm" <<'EOF'
region text, exec, align=16
contract two_args
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.ret0
	stack_net 0
end
two_args:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = a0
		ret
	end
caller:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		frame save abi.lr, align 16
			invoke two_args(a0, a1, a2)
		end
		ret
	end
end
EOF
if "$SAPPHIRE" build --no-cache -t "$HOST_ABI" --emit obj "$TMP/neg_arity.asm" -o "$TMP/neg_arity.o" 2>/dev/null; then
	echo "FAIL: expected compile error for invoke(...) contract arity mismatch" >&2
	exit 1
fi
echo "  [PASS] rejected invoke(...) contract arity mismatch"

# Negative test 2: field[...] on array field rejected
cat > "$TMP/neg_field.asm" <<'EOF'
struct Bad, layout=c
	arr: u8[8]
end
region text, exec, align=16
f:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = field[a0 + Bad.arr]
		ret
	end
end
EOF
if "$SAPPHIRE" build --no-cache -t "$HOST_ABI" --emit obj "$TMP/neg_field.asm" -o "$TMP/neg_field.o" 2>/dev/null; then
	echo "FAIL: expected compile error for field[...] on array field" >&2
	exit 1
fi
echo "  [PASS] rejected field[...] on non-scalar array field"

# Negative test 3: win64_x64 > 4 GP args rejected
cat > "$TMP/neg_win64.asm" <<'EOF'
region text, exec, align=16
f5:
	ret
caller:
	do
		frame save abi.lr, align 16
			invoke f5(1, 2, 3, 4, 5)
		end
		ret
	end
end
EOF
if "$SAPPHIRE" build --no-cache -t win64_x64 --emit obj "$TMP/neg_win64.asm" -o "$TMP/neg_win64.o" 2>/dev/null; then
	echo "FAIL: expected compile error for 5 GP args on win64_x64" >&2
	exit 1
fi
echo "  [PASS] rejected 5 GP args on win64_x64"

echo "ALL PORTABLE ERGO PART 2 TESTS PASSED!"
