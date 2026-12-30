#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Test portable .asm ergonomics Part 1 (select, smulh, umul128, addc, subb, atomics, fence, simd128) ==="

cat > "$TMP/ergo_p1.asm" <<'EOF'
import "std/host_exe.asm" as hex

org hex.ORG_BASE
emit hex.header_wx(entry=hex._start, text_end=text_end, mem_end=mem_end)
emit hex.start_main(entry_fn=main)

region text, requires=simd128, align=16
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3, p4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(slot64: u64, slot32: u64), align 16
			// 1. select(cond, a, b)
			p0 = 1
			p1 = 111
			p2 = 222
			p3 = select(p0, p1, p2)
			if p3 ~= 111 then
				r0 = 1
				goto .done
			end

			p0 = 0
			p3 = select(p0, p1, p2)
			if p3 ~= 222 then
				r0 = 2
				goto .done
			end

			// Aliasing: dst == a, dst == b, dst == cond
			p1 = 333
			p2 = 444
			p1 = select(p0, p1, p2)
			if p1 ~= 444 then
				r0 = 3
				goto .done
			end

			p0 = 1
			p1 = 555
			p2 = 666
			p2 = select(p0, p1, p2)
			if p2 ~= 555 then
				r0 = 4
				goto .done
			end

			// Comparison forms: ==, ~=, <u, <=u, >u, >=u, <s, <=s, >s, >=s
			p0 = -1
			p1 = 1
			p2 = 10
			p3 = 20
			p4 = select(p0 <s p1, p2, p3)
			if p4 ~= 10 then
				r0 = 5
				goto .done
			end
			p4 = select(p0 <u p1, p2, p3)
			if p4 ~= 20 then
				r0 = 6
				goto .done
			end
			p4 = select(p0 >u p1, p2, p3)
			if p4 ~= 10 then
				r0 = 7
				goto .done
			end
			p4 = select(p0 == p0, p2, p3)
			if p4 ~= 10 then
				r0 = 8
				goto .done
			end
			// dst aliases comparison lhs
			p0 = 5
			p1 = 10
			p0 = select(p0 <=u p1, p2, p3)
			if p0 ~= 10 then
				r0 = 9
				goto .done
			end

			// 2. smulh(a, b): (-2) * (1 << 63) = (-2) * (-2^63) = +2^64 -> hi = 1
			p0 = -2
			p1 = 1
			p1 <<= 63
			p2 = smulh(p0, p1)
			if p2 ~= 1 then
				r0 = 10
				goto .done
			end

			// smulh(-3, 5) = -15 -> hi = -1
			p0 = -3
			p1 = 5
			p2 = smulh(p0, p1)
			p4 = -1
			if p2 ~= p4 then
				r0 = 11
				goto .done
			end

			// 3. umul128(a, b): (2^64 - 1) * (2^64 - 1) = (2^64 - 2) * 2^64 + 1
			p0 = -1
			p1 = -1
			p2, p3 = umul128(p0, p1)
			if p2 ~= 1 then
				r0 = 12
				goto .done
			end
			p4 = -2
			if p3 ~= p4 then
				r0 = 13
				goto .done
			end

			// Aliasing: lo, hi = umul128(lo, hi)
			p0 = 1
			p0 <<= 32
			p1 = 2
			p1 <<= 32
			p0, p1 = umul128(p0, p1)
			if p0 ~= 0 then
				r0 = 14
				goto .done
			end
			if p1 ~= 2 then
				r0 = 15
				goto .done
			end

			// 4. addc(a, b, cin)
			p0 = -1
			p1 = 1
			p2 = 0
			p3, p4 = addc(p0, p1, p2)
			if p3 ~= 0 then
				r0 = 16
				goto .done
			end
			if p4 ~= 1 then
				r0 = 17
				goto .done
			end

			// addc with cin=1 and overflow: (-1) + (-1) + 1 = (2^64 - 1) + 2^64
			p0 = -1
			p1 = -1
			p2 = 1
			p3, p4 = addc(p0, p1, p2)
			p0 = -1
			if p3 ~= p0 then
				r0 = 18
				goto .done
			end
			if p4 ~= 1 then
				r0 = 19
				goto .done
			end

			// addc with no overflow, cin=1: 10 + 20 + 1 = 31, cout=0
			p0 = 10
			p1 = 20
			p2 = 1
			p0, p1 = addc(p0, p1, p2)
			if p0 ~= 31 then
				r0 = 20
				goto .done
			end
			if p1 ~= 0 then
				r0 = 21
				goto .done
			end

			// 5. subb(a, b, bin)
			// 5 - 10 - 0 -> diff=-5, bout=1
			p0 = 5
			p1 = 10
			p2 = 0
			p3, p4 = subb(p0, p1, p2)
			p0 = -5
			if p3 ~= p0 then
				r0 = 22
				goto .done
			end
			if p4 ~= 1 then
				r0 = 23
				goto .done
			end

			// 10 - 10 - 1 -> diff=-1, bout=1 (test diff == b aliasing too!)
			p0 = 10
			p1 = 10
			p2 = 1
			p1, p4 = subb(p0, p1, p2)
			p0 = -1
			if p1 ~= p0 then
				r0 = 24
				goto .done
			end
			if p4 ~= 1 then
				r0 = 25
				goto .done
			end

			// 20 - 5 - 1 -> diff=14, bout=0
			p0 = 20
			p1 = 5
			p2 = 1
			p3, p4 = subb(p0, p1, p2)
			if p3 ~= 14 then
				r0 = 26
				goto .done
			end
			if p4 ~= 0 then
				r0 = 27
				goto .done
			end

			// 6. fence + atomic.{store,load,xadd,xchg,cas}{32,64}
			fence acquire
			fence release
			fence seq_cst

			addr_stack @p0, frame.slot64
			p1 = 42
			atomic.store64(p0, p1, release)
			p2 = atomic.load64(p0, acquire)
			if p2 ~= 42 then
				r0 = 28
				goto .done
			end

			p1 = 8
			p2 = atomic.xadd64(p0, p1, acq_rel)
			if p2 ~= 42 then
				r0 = 29
				goto .done
			end
			p2 = atomic.load64(p0, seq_cst)
			if p2 ~= 50 then
				r0 = 30
				goto .done
			end

			p1 = 100
			p2 = atomic.xchg64(p0, p1, seq_cst)
			if p2 ~= 50 then
				r0 = 31
				goto .done
			end
			p2 = atomic.load64(p0, relaxed)
			if p2 ~= 100 then
				r0 = 32
				goto .done
			end

			// CAS success: 100 -> 200
			p1 = 100
			p2 = 200
			p3 = atomic.cas64(p0, p1, p2, seq_cst)
			if p3 ~= 100 then
				r0 = 33
				goto .done
			end
			p3 = atomic.load64(p0, acquire)
			if p3 ~= 200 then
				r0 = 34
				goto .done
			end

			// CAS failure: expected 100 (actual 200) -> returns 200, unchanged
			p1 = 100
			p2 = 300
			p3 = atomic.cas64(p0, p1, p2, acq_rel)
			if p3 ~= 200 then
				r0 = 35
				goto .done
			end
			p3 = atomic.load64(p0, acquire)
			if p3 ~= 200 then
				r0 = 36
				goto .done
			end

			// 32-bit atomics
			addr_stack @p0, frame.slot32
			p1 = 7
			atomic.store32(p0, p1, seq_cst)
			p2 = atomic.load32(p0, acquire)
			if p2 ~= 7 then
				r0 = 37
				goto .done
			end
			p1 = 5
			p2 = atomic.xadd32(p0, p1, relaxed)
			if p2 ~= 7 then
				r0 = 38
				goto .done
			end
			p2 = atomic.load32(p0, relaxed)
			if p2 ~= 12 then
				r0 = 39
				goto .done
			end
			p1 = 12
			p2 = 99
			p3 = atomic.cas32(p0, p1, p2, acq_rel)
			if p3 ~= 12 then
				r0 = 40
				goto .done
			end
			p3 = atomic.load32(p0, acquire)
			if p3 ~= 99 then
				r0 = 41
				goto .done
			end

			r0 = 0
			goto .done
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

# 1. Native execution across all 3 opt levels (none, safe, max)
HOST_ABI="aapcs64"
[ "$(uname -m)" = "x86_64" ] && HOST_ABI="sysv_x64"
for opt in none safe max; do
	"$SAPPHIRE" build --no-cache -t "$HOST_ABI" --opt "$opt" "$TMP/ergo_p1.asm" -o "$TMP/ergo_$opt"
	chmod +x "$TMP/ergo_$opt"
	"$TMP/ergo_$opt"
	echo "  [PASS] native $HOST_ABI --opt $opt"
done

# 2. Cross-compile across all 6 64-bit ABIs
for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --no-cache -t "$abi" --opt safe "$TMP/ergo_p1.asm" -o "$TMP/ergo_$abi"
	echo "  [PASS] cross-build $abi"
done

# 3. Verify select() emits branchless csel/cmov even at --opt none
if command -v objdump >/dev/null 2>&1; then
	cat > "$TMP/sel_obj.asm" <<'EOF'
region text, exec, align=16
export sel_fn
sel_fn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		r0 = select(a0, a1, a2)
		ret
	end
end
EOF
	"$SAPPHIRE" build --no-cache -t aapcs64 --opt none --emit obj "$TMP/sel_obj.asm" -o "$TMP/sel_a64.o"
	if ! objdump -d "$TMP/sel_a64.o" | grep -q "csel"; then
		echo "FAIL: expected branchless csel in aapcs64 --opt none" >&2
		exit 1
	fi
	echo "  [PASS] branchless csel verified at --opt none"
fi

# 4. Negative tests: lo == hi in umul128, invalid fence ordering
cat > "$TMP/neg_pair.asm" <<'EOF'
region text, exec, align=16
f:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		a0, a0 = umul128(a0, a1)
		ret
	end
end
EOF
if "$SAPPHIRE" build --no-cache -t "$HOST_ABI" --emit obj "$TMP/neg_pair.asm" -o "$TMP/neg_pair.o" 2>/dev/null; then
	echo "FAIL: expected error for aliased pair destinations" >&2
	exit 1
fi
echo "  [PASS] rejected aliased pair destinations"

cat > "$TMP/neg_fence.asm" <<'EOF'
region text, exec, align=16
f:
	do
		fence relaxed
		ret
	end
end
EOF
if "$SAPPHIRE" build --no-cache -t "$HOST_ABI" --emit obj "$TMP/neg_fence.asm" -o "$TMP/neg_fence.o" 2>/dev/null; then
	echo "FAIL: expected error for fence relaxed" >&2
	exit 1
fi
echo "  [PASS] rejected invalid fence ordering"

echo "ALL PORTABLE ERGO PART 1 TESTS PASSED!"
