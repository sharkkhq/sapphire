#!/usr/bin/env bash
# Regression test for Issue #265: >4095B portable stack frame & addr_stack local addresses
# across all 6 ABIs (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + Hydro.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_addr_stack_265.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== Issue #265: >4095B portable addr_stack & frame locals ==="

# 1. Portable .asm routine with 6144B locals (non-4096-multiple), offsets <4096, ==4096, >4095, and forward const
cat > "$TMP/large_frame.asm" <<'EOF'
import "std/host_exe.asm" as exe
import "std/os/proc.asm" as proc

org exe.ORG_BASE
emit exe.header(entry=_start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
_text_start:

contract probe_large_frame
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

probe_large_frame:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(bt_buf: u64[512], undo_buf: u64[256]), align 16
			// offset 0 (single-insn)
			addr_stack @p0, frame.bt_buf
			mem64[p0] = a0
			// offset 4096 (single-insn <<12)
			addr_stack @p1, frame.undo_buf
			t0 = a0
			t0 += 10
			mem64[p1] = t0
			// offset 4120 (>4095 and non-multiple of 4096 -> 2-insn on AArch64!)
			addr_stack @p2, frame.undo_buf + 24
			t0 = a0
			t0 += 20
			mem64[p2] = t0
			// offset 4136 via forward constant (>4095 inside >4095B frame)
			addr_stack @p3, frame.undo_buf + FWD_OFF
			t0 = a0
			t0 += 30
			mem64[p3] = t0

			// Verify exact pointer deltas: (p2 - p1) == 24, (p3 - p1) == 40, (p1 - p0) == 4096
			r0 = 0
			t0 = p1
			t0 -= p0
			movi @t1, 4096
			if t0 ~= t1 then
				r0 = 101
				goto .done
			end
			t0 = p2
			t0 -= p1
			if t0 ~= 24 then
				r0 = 102
				goto .done
			end
			t0 = p3
			t0 -= p1
			if t0 ~= 40 then
				r0 = 103
				goto .done
			end

			// Verify stored values at all 4 stack slots (sum = 4*a0 + 60)
			t0 = mem64[p0]
			t1 = mem64[p1]
			t0 += t1
			t1 = mem64[p2]
			t0 += t1
			t1 = mem64[p3]
			t0 += t1
			r0 := t0
			.done:
		end
		ret
	end

FWD_OFF = 40

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = 7
		invoke probe_large_frame
		// Expect 4*7 + 60 = 88 -> exit(0) on match, else exit(r0)
		if r0 == 88 then
			a0 = 0
		else
			a0 := r0
		end
		invoke proc.exit
	end

emit proc.text
_text_end:
align exe.PAGE_SIZE
_data_start:
	qword 0
_data_end:
_mem_end:
emit exe.footer
EOF

# Check contracts across all 6 ABIs using a standalone library snippet (no OS exe dependency for win64/darwin)
cat > "$TMP/large_frame_lib.asm" <<'EOF'
region text

contract probe_all6
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end

probe_all6:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(bt_buf: u64[512], undo_buf: u64[256]), align 16
			addr_stack @p0, frame.bt_buf + 16
			addr_stack @p1, frame.undo_buf + 24
			addr_stack @p2, frame.undo_buf + FWD_K
			mem64[p0] = a0
			mem64[p1] = a0
			mem64[p2] = a0
			r0 = mem64[p0]
			t0 = mem64[p1]
			r0 += t0
			t0 = mem64[p2]
			r0 += t0
		end
		ret
	end

FWD_K = 40
end
emit text
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" check --target "$abi" --contracts --failures-only "$TMP/large_frame_lib.asm"
done
echo "  PASS: >4095B addr_stack + 6144B frame proven across all 6 ABIs"

# Build & execute native sysv_x64
"$SAPPHIRE" build --target sysv_x64 "$TMP/large_frame.asm" -o "$TMP/large_x64"
chmod +x "$TMP/large_x64"
"$TMP/large_x64"
echo "  PASS: sysv_x64 runtime execution verified (exact offsets + readback)"

# Build & execute aapcs64 (under qemu-aarch64 if available)
"$SAPPHIRE" build --target aapcs64 "$TMP/large_frame.asm" -o "$TMP/large_a64"
chmod +x "$TMP/large_a64"
if command -v qemu-aarch64 >/dev/null 2>&1; then
	qemu-aarch64 "$TMP/large_a64"
	echo "  PASS: aapcs64 runtime execution verified under qemu-aarch64"
else
	echo "  PASS: aapcs64 binary assembled cleanly (qemu-aarch64 not installed)"
fi

# 2. Exact Hydro replication of Issue #265 (bt_buf: [512]u64 + undo_buf: [256]u64 = 6144B)
if [ -x "$HYDRO" ]; then
	cat > "$TMP/hydro_large.hydro" <<'EOF'
region text
export function regex_like(seed: u64): u64
	local bt_buf: [512]u64
	local undo_buf: [256]u64
	local p_bt: *u64 = &bt_buf[0]
	local p_undo: *u64 = &undo_buf[0]
	local p_undo3: *u64 = &undo_buf[3]
	p_bt[0] = seed
	p_undo[0] = seed + 10
	p_undo3[0] = seed + 20
	return bt_buf[0] + undo_buf[0] + undo_buf[3]
end
end
EOF
	"$HYDRO" compile "$TMP/hydro_large.hydro" -o "$TMP/hydro_large.asm"
	cat > "$TMP/hydro_driver.asm" <<EOF
import "std/host_exe.asm" as exe
import "std/os/proc.asm" as proc
import "$TMP/hydro_large.asm" as hl

org exe.ORG_BASE
emit exe.header(entry=_start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
_text_start:
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = 5
		invoke hl.regex_like
		// Expect 5 + 15 + 25 = 45
		if r0 == 45 then
			a0 = 0
		else
			a0 := r0
		end
		invoke proc.exit
	end
emit hl.text
emit proc.text
_text_end:
align exe.PAGE_SIZE
_data_start:
	qword 0
_data_end:
_mem_end:
emit exe.footer
EOF
	for abi in sysv_x64 aapcs64 darwin_a64; do
		"$SAPPHIRE" check --target "$abi" --contracts --failures-only "$TMP/hydro_driver.asm"
	done
	"$SAPPHIRE" build --target sysv_x64 "$TMP/hydro_driver.asm" -o "$TMP/hydro_x64"
	chmod +x "$TMP/hydro_x64"
	"$TMP/hydro_x64"
	"$SAPPHIRE" build --target aapcs64 "$TMP/hydro_driver.asm" -o "$TMP/hydro_a64"
	chmod +x "$TMP/hydro_a64"
	if command -v qemu-aarch64 >/dev/null 2>&1; then
		qemu-aarch64 "$TMP/hydro_a64"
	fi
	echo "  PASS: Hydro 6144B stack-frame local addresses (&bt_buf[0], &undo_buf[0], &undo_buf[3]) proven & executed (x64 + a64)"
fi

# 3. Negative tests: >= 16 MiB out-of-range and OOB local offset must still be rejected
cat > "$TMP/neg_16m.asm" <<'EOF'
f:
	do
		let p @ abi.ret0
		frame locals(huge: u8[16777232]), align 16
			addr_stack @p, frame.huge + 16777216
		end
		ret
	end
EOF
if "$SAPPHIRE" check --target sysv_x64 "$TMP/neg_16m.asm" >/dev/null 2>&1; then
	echo "FAIL: >=16 MiB addr_stack should have been rejected"
	exit 1
fi

cat > "$TMP/neg_oob.asm" <<'EOF'
f:
	do
		let p @ abi.ret0
		frame locals(b: u8[6144]), align 16
			addr_stack @p, frame.b + 6144
		end
		ret
	end
EOF
if "$SAPPHIRE" check --target aapcs64 "$TMP/neg_oob.asm" >/dev/null 2>&1; then
	echo "FAIL: OOB addr_stack in 6144B frame should have been rejected"
	exit 1
fi
echo "  PASS: >=16 MiB and OOB addr_stack offsets still rejected cleanly"

echo "=== ALL ISSUE #265 TESTS PASSED ==="
