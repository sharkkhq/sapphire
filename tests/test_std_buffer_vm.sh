#!/usr/bin/env bash
# tests/test_std_buffer_vm.sh — Focused verification for checked growth,
# L0 allocator memory layouts, and the L2 VM-backed buffer.
#
# Covers:
#   - 0-byte import for std/alloc/{layout,growth,buffer_vm}.asm across all 6 ABIs
#   - growth.asm region text standalone emission (usable by compiler / no deps)
#   - Direct 6-ABI check (--check-unemitted --std-pin --pin-safe --lint --fmt)
#   - Combined emitted 6-ABI contract & pin-safety proof
#   - Dual-arch Linux runtime (sysv_x64 + aapcs64):
#       * growth.next_capacity deterministic vectors, saturation/overflow rejection,
#         doubling overflow fallback and byte-overflow fallback
#       * VmBuffer init/reset/destroy/get/put/remove/truncate/append, page-aligned
#         mapping invariants, remap growth across page boundary preserving bytes,
#         strided 4-byte elements, overflow rejection with state preservation,
#         null/invalid/range negatives, idempotent destroy
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
source "$ROOT/tests/test_common.sh"

ALL_ABIS="sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64"
MODS=(
	std/alloc/layout.asm
	std/alloc/growth.hydro
	std/alloc/buffer_vm.asm
)

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee across all 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/alloc/layout.asm" as lay
import "std/alloc/growth.hydro" as growth
import "std/alloc/buffer_vm.asm" as vb
EOF
for tgt in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$KY" build --target "$tgt" "$TMP/import_only.asm" -o "$TMP/imp_${tgt}.bin"
	sz=$(wc -c < "$TMP/imp_${tgt}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $tgt (expected 0)"
		exit 1
	fi
done
echo "PASS: all three modules emit 0 bytes on import across all 6 ABIs."

echo "=== 2. growth.asm Standalone Region Text Proof ==="
cat > "$TMP/growth_standalone.asm" <<'EOF'
import "std/alloc/growth.hydro" as growth

org 0x400000
emit growth.text
EOF
"$KY" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe --lint --fmt std/alloc/growth.hydro >/dev/null
for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/growth_standalone.asm" -o "$TMP/growth_${tgt}.bin"
	sz=$(wc -c < "$TMP/growth_${tgt}.bin")
	if [ "$sz" -le 0 ]; then
		echo "FAIL: standalone growth.text emitted no bytes on $tgt"
		exit 1
	fi
done
if grep -qE '^\s*(import\s)' "$ROOT/std/alloc/growth.hydro"; then
	echo "FAIL: growth.asm must remain standalone (no direct/recursive imports)"
	exit 1
fi
echo "PASS: growth.text emits standalone on sysv_x64 & aapcs64 with zero imports."

echo "=== 3. Direct 6-ABI Contract / Pin-Safety / Lint / Format Checks ==="
for mod in "${MODS[@]}"; do
	out=$("$KY" check --target "$ALL_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/$mod" 2>&1)
	ok=$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings' || true)
	if [ "$ok" -ne 6 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct 6-ABI check failed on $mod (summaries=$ok/6)"
		exit 1
	fi
done
echo "PASS: 6/6 ABIs clean for layout.asm, growth.asm, and buffer_vm.asm."

echo "=== 4. Combined Emitted 6-ABI Contract & Pin-Safety Proof ==="
cat > "$TMP/emit_all.asm" <<'EOF'
import "std/alloc/layout.asm" as lay
import "std/alloc/growth.hydro" as growth
import "std/alloc/buffer_vm.asm" as vb
import "std/mem.hydro" as mem
import "std/os/vm.asm" as vm

org 0x400000
emit growth.text
emit mem.text
emit vm.text
emit vb.text
if_abi win64
	align 8
	emit vm.iat
	align 4
	emit vm.idt
	align 8
	emit vm.rdata
end
EOF
out=$("$KY" check --target "$ALL_ABIS" --contracts --pin-safe "$TMP/emit_all.asm" 2>&1)
if printf '%s\n' "$out" | grep -qE 'error:|VIOLATED|UNPROVEN|[1-9][0-9]* findings'; then
	printf '%s\n' "$out"
	echo "FAIL: combined emitted 6-ABI check failed"
	exit 1
fi
echo "PASS: combined emitted regions prove clean on all 6 ABIs."

echo "=== 5. Dual-Arch Linux Runtime (sysv_x64 + aapcs64) ==="
cat > "$TMP/test_bvm.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as sys
import "std/alloc/growth.hydro" as growth
import "std/alloc/buffer_vm.asm" as vb
import "std/mem.hydro" as mem
import "std/os/vm.asm" as vm

org 0x400000
emit elf.wx_data(entry=_start, text_end=text_end, data_end=data_end, mem_end=data_end)

contract fail
	inputs    abi.arg0
	outputs   none
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

contract _start
	inputs    none
	outputs   none
	clobbers  abi.volatile, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
	stack_max 512
	noreturn
end

fail:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let p0 @ abi.s0, p1 @ abi.s1, p2 @ abi.s2, p3 @ abi.s3
		let b @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16

			// ================================================================
			// A. growth.next_capacity deterministic & overflow vectors
			// ================================================================
			a0 = 0
			a1 = 0
			a2 = 8
			invoke growth.next_capacity
			if r0 ~= 0 then
				a0 = 1
				invoke fail
			end

			a0 = 0
			a1 = 1
			a2 = 8
			invoke growth.next_capacity
			if r0 ~= 8 then
				a0 = 2
				invoke fail
			end

			a0 = 8
			a1 = 9
			a2 = 8
			invoke growth.next_capacity
			if r0 ~= 16 then
				a0 = 3
				invoke fail
			end

			a0 = 8
			a1 = 8
			a2 = 8
			invoke growth.next_capacity
			if r0 ~= 8 then
				a0 = 4
				invoke fail
			end

			a0 = 10
			a1 = 9
			a2 = 4
			invoke growth.next_capacity
			if r0 ~= 10 then
				a0 = 5
				invoke fail
			end

			a0 = 0
			a1 = 1
			a2 = 0
			invoke growth.next_capacity
			if r0 ~= 0 then
				a0 = 6
				invoke fail
			end

			// required * elem overflow (2^61 * 8 == 2^64) -> 0
			a0 = 0
			movi @a1, 0x2000000000000000
			a2 = 8
			invoke growth.next_capacity
			if r0 ~= 0 then
				a0 = 7
				invoke fail
			end

			// huge stride overflow required=2 -> 0
			a0 = 0
			a1 = 2
			movi @a2, 0xFFFFFFFFFFFFFFFF
			invoke growth.next_capacity
			if r0 ~= 0 then
				a0 = 8
				invoke fail
			end

			// existing old * elem overflow -> 0
			movi @a0, 0x2000000000000000
			a1 = 1
			a2 = 8
			invoke growth.next_capacity
			if r0 ~= 0 then
				a0 = 9
				invoke fail
			end

			// huge stride with required=1 falls back to exact required
			a0 = 0
			a1 = 1
			movi @a2, 0xFFFFFFFFFFFFFFFF
			invoke growth.next_capacity
			if r0 ~= 1 then
				a0 = 10
				invoke fail
			end

			// doubling element-count overflow -> exact required
			movi @a0, 0x8000000000000000
			movi @a1, 0x8000000000000001
			a2 = 1
			invoke growth.next_capacity
			movi @t0, 0x8000000000000001
			if r0 ~= t0 then
				a0 = 11
				invoke fail
			end
			// byte-capacity overflow during doubling -> exact required
			// old=2^62, elem=2 (fits 2^63), required=2^62+1; double would need 2^64 bytes.
			movi @a0, 0x4000000000000000
			movi @a1, 0x4000000000000001
			a2 = 2
			invoke growth.next_capacity
			movi @t0, 0x4000000000000001
			if r0 ~= t0 then
				a0 = 12
				invoke fail
			end

			// ================================================================
			a0 = 1
			a1 = 2
			a2 = 8
			invoke growth.next_capacity
			if r0 ~= 8 then
				a0 = 108
				invoke fail
			end

			a0 = 3
			a1 = 8
			a2 = 16
			invoke growth.required_bytes
			if r0 ~= 40 then
				a0 = 110
				invoke fail
			end
			a0 = -1
			a1 = 1
			a2 = 2
			invoke growth.required_bytes
			if r0 ~= 0 then
				a0 = 111
				invoke fail
			end
			a0 = 19
			a1 = 3
			invoke growth.align_up
			if r0 ~= 0 then
				a0 = 112
				invoke fail
			end

			// B. VmBuffer negative init/destroy cases
			// ================================================================
			a0 = 0
			a1 = 1
			a2 = 0
			invoke vb.init
			movi @t0, vb.ERR_INVALID
			if r0 ~= t0 then
				a0 = 20
				invoke fail
			end

			addr.near @a0, g_buf
			a1 = 0
			a2 = 0
			invoke vb.init
			movi @t0, vb.ERR_INVALID
			if r0 ~= t0 then
				a0 = 21
				invoke fail
			end

			addr.near @a0, g_buf
			movi @a1, 0x100000000
			movi @a2, 0x100000000
			invoke vb.init
			movi @t0, vb.ERR_OVERFLOW
			if r0 ~= t0 then
				a0 = 22
				invoke fail
			end

			// Lazy (initial_capacity=0) byte buffer init
			addr.near @a0, g_buf
			a1 = 1
			a2 = 0
			invoke vb.init
			if r0 ~= vb.OK then
				a0 = 23
				invoke fail
			end
			addr.near @p0, g_buf
			t0 = mem64[p0 + vb.VmBuffer.data]
			if t0 ~= 0 then
				a0 = 24
				invoke fail
			end
			t0 = mem64[p0 + vb.VmBuffer.len]
			if t0 ~= 0 then
				a0 = 25
				invoke fail
			end
			t0 = mem64[p0 + vb.VmBuffer.capacity]
			if t0 ~= 0 then
				a0 = 26
				invoke fail
			end
			t0 = mem64[p0 + vb.VmBuffer.element_bytes]
			if t0 ~= 1 then
				a0 = 27
				invoke fail
			end

			// null accessors return 0; reset(null) invalid
			a0 = 0
			invoke vb.len
			if r0 ~= 0 then
				a0 = 28
				invoke fail
			end
			a0 = 0
			invoke vb.capacity
			if r0 ~= 0 then
				a0 = 29
				invoke fail
			end
			a0 = 0
			invoke vb.data
			if r0 ~= 0 then
				a0 = 30
				invoke fail
			end
			a0 = 0
			invoke vb.reset
			movi @t0, vb.ERR_INVALID
			if r0 ~= t0 then
				a0 = 31
				invoke fail
			end

			// ================================================================
			// C. append growth, page invariants, remap preservation, reset/truncate
			// ================================================================
			addr.near @a0, g_buf
			addr.near @a1, g_hello
			a2 = 5
			invoke vb.append
			if r0 ~= vb.OK then
				a0 = 40
				invoke fail
			end

			addr.near @a0, g_buf
			invoke vb.len
			if r0 ~= 5 then
				a0 = 41
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.capacity
			if r0 <u 5 then
				a0 = 42
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.data
			p1 = r0
			if p1 == 0 then
				a0 = 43
				invoke fail
			end
			t0 = p1
			t0 &= 4095
			if t0 ~= 0 then
				a0 = 44
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.mapped_bytes
			p2 = r0
			if p2 == 0 then
				a0 = 45
				invoke fail
			end
			t0 = p2
			t0 &= 4095
			if t0 ~= 0 then
				a0 = 46
				invoke fail
			end
			// First bytes equal "hello"
			t0 = mem8[p1 + 0]
			if t0 ~= 104 then
				a0 = 47
				invoke fail
			end
			t0 = mem8[p1 + 4]
			if t0 ~= 111 then
				a0 = 48
				invoke fail
			end

			// Fill 4096-byte source with 0x5A and append -> crosses initial 8-byte cap
			addr.near @a0, g_big
			a1 = 0x5A
			a2 = 4096
			invoke mem.set

			addr.near @a0, g_buf
			addr.near @a1, g_big
			a2 = 4096
			invoke vb.append
			if r0 ~= vb.OK then
				a0 = 50
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.len
			movi @a3, 4101
			if r0 ~= a3 then
				a0 = 51
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.capacity
			movi @a3, 4101
			if r0 <u a3 then
				a0 = 52
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.mapped_bytes
			p2 = r0
			movi @a3, 4101
			if p2 <u a3 then
				a0 = 53
				invoke fail
			end
			t0 = p2
			t0 &= 4095
			if t0 ~= 0 then
				a0 = 54
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.data
			p1 = r0
			// Preserved prefix after remap/remapping growth
			t0 = mem8[p1 + 0]
			if t0 ~= 104 then
				a0 = 55
				invoke fail
			end
			t0 = mem8[p1 + 4]
			if t0 ~= 111 then
				a0 = 56
				invoke fail
			end
			t0 = mem8[p1 + 5]
			if t0 ~= 0x5A then
				a0 = 57
				invoke fail
			end
			p3 = p1
			movi @t0, 4100
			p3 += t0
			t0 = mem8[p3]
			if t0 ~= 0x5A then
				a0 = 58
				invoke fail
			end

			// Self-append across a mapping growth, including a nonzero offset.
			addr.near @a0, g_buf
			a1 = p1
			a1 += 1
			movi @a2, 4100
			invoke vb.append
			if r0 ~= vb.OK then
				a0 = 104
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.data
			movi @t0, 4101
			t1 = mem8[r0 + t0]
			if t1 ~= 'e' then
				a0 = 105
				invoke fail
			end

			// ensure_capacity with required <= cap is a no-op returning OK
			addr.near @a0, g_buf
			invoke vb.capacity
			p3 = r0
			addr.near @a0, g_buf
			a1 = 4101
			invoke vb.ensure_capacity
			if r0 ~= vb.OK then
				a0 = 59
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.capacity
			if r0 ~= p3 then
				a0 = 60
				invoke fail
			end

			// reset keeps capacity and mapping, zeroes len
			addr.near @a0, g_buf
			invoke vb.reset
			if r0 ~= vb.OK then
				a0 = 61
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.len
			if r0 ~= 0 then
				a0 = 62
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.capacity
			if r0 ~= p3 then
				a0 = 63
				invoke fail
			end

			// append 5 again, truncate and out-of-range truncate
			addr.near @a0, g_buf
			addr.near @a1, g_hello
			a2 = 5
			invoke vb.append
			if r0 ~= vb.OK then
				a0 = 64
				invoke fail
			end
			addr.near @a0, g_buf
			a1 = 3
			invoke vb.truncate
			if r0 ~= vb.OK then
				a0 = 65
				invoke fail
			end
			addr.near @a0, g_buf
			a1 = 6
			invoke vb.truncate
			movi @t0, vb.ERR_RANGE
			if r0 ~= t0 then
				a0 = 66
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.len
			if r0 ~= 3 then
				a0 = 67
				invoke fail
			end

			addr.near @a0, g_buf
			addr.near @a1, g_hello
			a2 = -1
			invoke vb.append
			t0 = vb.ERR_OVERFLOW
			if r0 ~= t0 then
				a0 = 109
				invoke fail
			end

			// Overflow ensure_capacity rejected and state preserved
			addr.near @p0, g_buf
			t0 = mem64[p0 + vb.VmBuffer.data]
			p1 = t0
			t1 = mem64[p0 + vb.VmBuffer.capacity]
			p2 = t1
			addr.near @a0, g_buf
			movi @a1, 0xFFFFFFFFFFFFFFFF
			invoke vb.ensure_capacity
			movi @t0, vb.ERR_OVERFLOW
			if r0 ~= t0 then
				a0 = 68
				invoke fail
			end
			addr.near @p0, g_buf
			t0 = mem64[p0 + vb.VmBuffer.data]
			if t0 ~= p1 then
				a0 = 69
				invoke fail
			end
			t0 = mem64[p0 + vb.VmBuffer.capacity]
			if t0 ~= p2 then
				a0 = 70
				invoke fail
			end

			// ================================================================
			// D. Byte get/put/remove and range negatives
			// ================================================================
			addr.near @a0, g_buf
			a1 = 1
			addr.near @a2, g_out
			invoke vb.get
			if r0 ~= vb.OK then
				a0 = 71
				invoke fail
			end
			addr.near @t0, g_out
			t1 = mem8[t0]
			if t1 ~= 101 then
				a0 = 72
				invoke fail
			end

			// out-of-range get/put/remove
			addr.near @a0, g_buf
			a1 = 3
			addr.near @a2, g_out
			invoke vb.get
			movi @t0, vb.ERR_RANGE
			if r0 ~= t0 then
				a0 = 73
				invoke fail
			end
			addr.near @a0, g_buf
			a1 = 3
			addr.near @a2, g_out
			invoke vb.put
			movi @t0, vb.ERR_RANGE
			if r0 ~= t0 then
				a0 = 74
				invoke fail
			end
			addr.near @a0, g_buf
			a1 = 3
			invoke vb.remove
			movi @t0, vb.ERR_RANGE
			if r0 ~= t0 then
				a0 = 75
				invoke fail
			end

			// put index 1 <- 'E', get back
			addr.near @a0, g_buf
			a1 = 1
			addr.near @a2, g_cap_e
			invoke vb.put
			if r0 ~= vb.OK then
				a0 = 76
				invoke fail
			end
			addr.near @a0, g_buf
			a1 = 1
			addr.near @a2, g_out
			invoke vb.get
			if r0 ~= vb.OK then
				a0 = 77
				invoke fail
			end
			addr.near @t0, g_out
			t1 = mem8[t0]
			if t1 ~= 69 then
				a0 = 78
				invoke fail
			end

			// remove index 0 -> len 2, remaining "El"
			addr.near @a0, g_buf
			a1 = 0
			invoke vb.remove
			if r0 ~= vb.OK then
				a0 = 79
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.len
			if r0 ~= 2 then
				a0 = 80
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.data
			p1 = r0
			t0 = mem8[p1 + 0]
			if t0 ~= 69 then
				a0 = 81
				invoke fail
			end
			t0 = mem8[p1 + 1]
			if t0 ~= 108 then
				a0 = 82
				invoke fail
			end

			// null src/append invalid
			addr.near @a0, g_buf
			a1 = 0
			a2 = 1
			invoke vb.append
			movi @t0, vb.ERR_INVALID
			if r0 ~= t0 then
				a0 = 83
				invoke fail
			end

			// destroy byte buffer (idempotent)
			addr.near @a0, g_buf
			invoke vb.destroy
			if r0 ~= vb.OK then
				a0 = 84
				invoke fail
			end
			addr.near @p0, g_buf
			t0 = mem64[p0 + vb.VmBuffer.data]
			if t0 ~= 0 then
				a0 = 85
				invoke fail
			end
			t0 = mem64[p0 + vb.VmBuffer.mapped_bytes]
			if t0 ~= 0 then
				a0 = 86
				invoke fail
			end
			addr.near @a0, g_buf
			invoke vb.destroy
			if r0 ~= vb.OK then
				a0 = 87
				invoke fail
			end

			// ================================================================
			// E. Strided 4-byte element buffer
			// ================================================================
			addr.near @p0, g_ints
			movi @t0, 0x04030201
			mem32[p0 + 0] = t0:32
			movi @t0, 0x08070605
			mem32[p0 + 4] = t0:32
			movi @t0, 0x0C0B0A09
			mem32[p0 + 8] = t0:32
			movi @t0, 0x100F0E0D
			mem32[p0 + 12] = t0:32

			addr.near @a0, g_buf4
			a1 = 4
			a2 = 8
			invoke vb.init
			if r0 ~= vb.OK then
				a0 = 90
				invoke fail
			end
			addr.near @a0, g_buf4
			invoke vb.element_bytes
			if r0 ~= 4 then
				a0 = 91
				invoke fail
			end
			addr.near @a0, g_buf4
			invoke vb.mapped_bytes
			p1 = r0
			t0 = p1
			t0 &= 4095
			if t0 ~= 0 then
				a0 = 92
				invoke fail
			end
			addr.near @a0, g_buf4
			addr.near @a1, g_ints
			a2 = 4
			invoke vb.append
			if r0 ~= vb.OK then
				a0 = 93
				invoke fail
			end
			addr.near @a0, g_buf4
			invoke vb.len
			if r0 ~= 4 then
				a0 = 94
				invoke fail
			end

			// get element 2 -> 0x0C0B0A09
			addr.near @a0, g_buf4
			a1 = 2
			addr.near @a2, g_out4
			invoke vb.get
			if r0 ~= vb.OK then
				a0 = 95
				invoke fail
			end
			addr.near @t0, g_out4
			t1 = mem64[t0]
			movi @a3, 0x0C0B0A09
			if t1 ~= a3 then
				a0 = 96
				invoke fail
			end

			// remove index 1 -> remaining elements [0,2,3]; len 3
			addr.near @a0, g_buf4
			a1 = 1
			invoke vb.remove
			if r0 ~= vb.OK then
				a0 = 97
				invoke fail
			end
			addr.near @a0, g_buf4
			invoke vb.len
			if r0 ~= 3 then
				a0 = 98
				invoke fail
			end
			addr.near @a0, g_buf4
			a1 = 1
			addr.near @a2, g_out4
			invoke vb.get
			if r0 ~= vb.OK then
				a0 = 99
				invoke fail
			end
			addr.near @t0, g_out4
			t1 = mem32[t0]
			movi @a3, 0x0C0B0A09
			if t1 ~= a3 then
				a0 = 100
				invoke fail
			end

			// truncate to 2 then destroy
			addr.near @a0, g_buf4
			a1 = 2
			invoke vb.truncate
			if r0 ~= vb.OK then
				a0 = 101
				invoke fail
			end
			addr.near @a0, g_buf4
			a1 = 3
			invoke vb.resize
			if r0 ~= vb.OK then
				a0 = 106
				invoke fail
			end
			addr.near @a0, g_buf4
			invoke vb.data
			t0:32 = mem32[r0 + 8]
			if t0 ~= 0 then
				a0 = 107
				invoke fail
			end
			addr.near @a0, g_buf4
			invoke vb.destroy
			if r0 ~= vb.OK then
				a0 = 102
				invoke fail
			end
			addr.near @a0, g_buf4
			invoke vb.destroy
			if r0 ~= vb.OK then
				a0 = 103
				invoke fail
			end

			a0 = 0
			invoke fail
		end
	end

emit growth.text
emit mem.text
emit vm.text
emit vb.text

align 4096
text_end:
align 8
g_buf:    fill 40, 0
g_buf4:   fill 40, 0
g_hello:  cstr "hello"
g_cap_e:  byte "E", 0
g_out:    fill 8, 0
g_out4:   fill 8, 0
g_ints:   fill 16, 0
g_big:    fill 4096, 0

align 16
data_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts --failures-only "$TMP/test_bvm.asm"

"$KY" build --target sysv_x64 --prune --opt max "$TMP/test_bvm.asm" -o "$TMP/bvm_x64"
chmod +x "$TMP/bvm_x64"
run_x64 "$TMP/bvm_x64"
echo "PASS: sysv_x64 runtime vectors"

"$KY" build --target aapcs64 --prune --opt max "$TMP/test_bvm.asm" -o "$TMP/bvm_a64"
chmod +x "$TMP/bvm_a64"
run_a64 "$TMP/bvm_a64"
echo "PASS: aapcs64 runtime vectors"

echo "PASS: test_std_buffer_vm (all checks green)"
