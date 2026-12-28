#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
HY="$ROOT/hydro"

TMP="$(mktemp -d /tmp/opencode/test_std_rangemap.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/ds/rangemap.hydro" as rm
EOF

for target in sysv_x64 aapcs64; do
    "$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz="$(wc -c < "$TMP/imp_${target}.bin")"
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only std/ds/rangemap.hydro emitted $sz bytes on $target"
        exit 1
    fi
done

if grep -rnE '(os/linux|abi/linux|sys_trap|syscall|\bsvc\b|^\s*pin\b|region\s+(data|bss))' "$ROOT/std/ds/rangemap.hydro"; then
    echo "FAIL: std/ds/rangemap.hydro violates Layer 1 freestanding boundary"
    exit 1
fi
echo "PASS: 0-byte import and Layer 1 purity verified."

echo "=== 2. 6-ABI Pin-Safe Contract Proof ==="
"$KY" check \
    --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
    --check-unemitted --std-pin --pin-safe --lint --fmt \
    "$ROOT/std/ds/rangemap.hydro"
echo "PASS: All 6 ABIs proven with 0 findings."

echo "=== 3. Runtime Vector Suite (Hydro FFI + Dual-Arch Execution) ==="
cat > "$TMP/test_logic.hydro" <<'EOF'
import "std/ds/rangemap.hydro" as rm

region text
	export function run_vectors(): u64
		local inputs: [8]rm.RangeInput
		local out: [16]rm.FlatRange
		local scratch: [16]u64
		local desc: rm.FlattenDesc

		// --- Vector 1: Null desc -> (0, false) ---
		local cnt, ok = rm.flatten(0 as *const rm.FlattenDesc)
		if ok or cnt ~= 0 then
			return 1
		end

		// --- Vector 2: Empty input_count == 0 -> (0, true) ---
		desc.inputs = 0
		desc.input_count = 0
		desc.out = 0
		desc.out_cap = 0
		desc.scratch = 0
		desc.scratch_cap = 0
		local cnt2, ok2 = rm.flatten(&desc)
		if (not ok2) or cnt2 ~= 0 then
			return 2
		end

		// --- Vector 2b: All zero-size inputs with input_count > 0 -> (0, true) ---
		inputs[0].start = 0x1000
		inputs[0].size = 0
		inputs[0].payload = 1
		inputs[0].offset = 0
		inputs[0].priority = 0
		inputs[0].tag = 0
		desc.inputs = &inputs[0] as u64
		desc.input_count = 1
		desc.out = &out[0] as u64
		desc.out_cap = 16
		desc.scratch = &scratch[0] as u64
		desc.scratch_cap = 2
		local cnt2b, ok2b = rm.flatten(&desc)
		if (not ok2b) or cnt2b ~= 0 then
			return 3
		end

		// --- Vector 2c: Null inputs/scratch/out rejection ---
		desc.inputs = 0
		local _, ok_ni = rm.flatten(&desc)
		if ok_ni then
			return 4
		end
		desc.inputs = &inputs[0] as u64
		desc.scratch = 0
		local _, ok_ns = rm.flatten(&desc)
		if ok_ns then
			return 5
		end
		desc.scratch = &scratch[0] as u64
		inputs[0].size = 0x100
		desc.out = 0
		local _, ok_no = rm.flatten(&desc)
		if ok_no then
			return 6
		end

		// --- Vector 3: Priority occlusion (INT32_MIN / INT32_MAX), tie-break, left-clip offset, genuine hole ---
		// Input 0: [0x1000, 0x5000) prio=-2147483648 (INT32_MIN), payload=100, offset=0x200, tag=1
		inputs[0].start = 0x1000
		inputs[0].size = 0x4000
		inputs[0].payload = 100
		inputs[0].offset = 0x200
		inputs[0].priority = -2147483647 - 1
		inputs[0].tag = 1
		// Input 1: [0x2000, 0x3000) prio=2147483647 (INT32_MAX), payload=200, offset=0, tag=2
		inputs[1].start = 0x2000
		inputs[1].size = 0x1000
		inputs[1].payload = 200
		inputs[1].offset = 0
		inputs[1].priority = 2147483647
		inputs[1].tag = 2
		// Input 2: [0x2800, 0x3800) prio=2147483647, payload=300, offset=0x10, tag=3 (equal prio -> later index wins)
		inputs[2].start = 0x2800
		inputs[2].size = 0x1000
		inputs[2].payload = 300
		inputs[2].offset = 0x10
		inputs[2].priority = 2147483647
		inputs[2].tag = 3
		// Input 3: genuine hole [0x5000, 0x7000), then [0x7000, 0x8000) prio=0, payload=400, tag=4
		inputs[3].start = 0x7000
		inputs[3].size = 0x1000
		inputs[3].payload = 400
		inputs[3].offset = 0x50
		inputs[3].priority = 0
		inputs[3].tag = 4

		desc.inputs = &inputs[0] as u64
		desc.input_count = 4
		desc.out = &out[0] as u64
		desc.out_cap = 5
		desc.scratch = &scratch[0] as u64
		desc.scratch_cap = 8 // exact fit: 2 * input_count
		local cnt3, ok3 = rm.flatten(&desc)
		if (not ok3) or cnt3 ~= 5 then
			return 10
		end
		// Verify all fields including priority and tag!
		if out[0].start ~= 0x1000 or out[0].size ~= 0x1000 or out[0].payload ~= 100 or out[0].offset ~= 0x200 or out[0].priority ~= (-2147483647 - 1) or out[0].tag ~= 1 then
			return 11
		end
		if out[1].start ~= 0x2000 or out[1].size ~= 0x800 or out[1].payload ~= 200 or out[1].offset ~= 0 or out[1].priority ~= 2147483647 or out[1].tag ~= 2 then
			return 12
		end
		if out[2].start ~= 0x2800 or out[2].size ~= 0x1000 or out[2].payload ~= 300 or out[2].offset ~= 0x10 or out[2].priority ~= 2147483647 or out[2].tag ~= 3 then
			return 13
		end
		if out[3].start ~= 0x3800 or out[3].size ~= 0x1800 or out[3].payload ~= 100 or out[3].offset ~= 0x2A00 or out[3].priority ~= (-2147483647 - 1) or out[3].tag ~= 1 then
			return 14
		end
		if out[4].start ~= 0x7000 or out[4].size ~= 0x1000 or out[4].payload ~= 400 or out[4].offset ~= 0x50 or out[4].priority ~= 0 or out[4].tag ~= 4 then
			return 15
		end

		// Partial-capacity failure (out_cap == needed - 1)
		desc.out_cap = 4
		local _, ok_pcap = rm.flatten(&desc)
		if ok_pcap then
			return 16
		end

		// Lookup, lookup_next, contains across holes & boundaries
		if rm.lookup(0 as *const rm.FlatRange, 5, 0x1000) ~= -1 then
			return 17
		end
		if rm.lookup(&out[0], 0, 0x1000) ~= -1 then
			return 18
		end
		if rm.lookup(&out[0], cnt3, 0x0FFF) ~= -1 then
			return 19
		end
		if rm.lookup(&out[0], cnt3, 0x1000) ~= 0 then
			return 20
		end
		if rm.lookup(&out[0], cnt3, 0x5000) ~= -1 then
			return 21
		end
		if rm.lookup(&out[0], cnt3, 0x6FFF) ~= -1 then
			return 22
		end
		if rm.lookup(&out[0], cnt3, 0x7000) ~= 4 then
			return 23
		end
		if rm.lookup(&out[0], cnt3, 0x8000) ~= -1 then
			return 24
		end
		// lookup_next at exact end 0x5000 and inside hole 0x6000 must return index 4!
		if rm.lookup_next(&out[0], cnt3, 0x0) ~= 0 then
			return 25
		end
		if rm.lookup_next(&out[0], cnt3, 0x5000) ~= 4 then
			return 26
		end
		if rm.lookup_next(&out[0], cnt3, 0x6000) ~= 4 then
			return 27
		end
		if rm.lookup_next(&out[0], cnt3, 0x8000) ~= -1 then
			return 28
		end
		if (not rm.contains(&out[0], cnt3, 0x7FFF)) or rm.contains(&out[0], cnt3, 0x5000) then
			return 29
		end

		// --- Vector 4: Top-of-64-bit space & occlusion at 0xFFFFFFFFFFFFFFFF ---
		inputs[0].start = 0xFFFFFFFFFFFFF000
		inputs[0].size = 0x1000
		inputs[0].payload = 777
		inputs[0].offset = 0
		inputs[0].priority = 1
		inputs[0].tag = 7
		inputs[1].start = 0xFFFFFFFFFFFFFFFF
		inputs[1].size = 1
		inputs[1].payload = 888
		inputs[1].offset = 0
		inputs[1].priority = 2
		inputs[1].tag = 8
		desc.input_count = 2
		desc.out_cap = 16
		desc.scratch_cap = 16
		local cnt4, ok4 = rm.flatten(&desc)
		if (not ok4) or cnt4 ~= 2 then
			return 30
		end
		if out[0].start ~= 0xFFFFFFFFFFFFF000 or out[0].size ~= 0xFFF or out[0].payload ~= 777 then
			return 31
		end
		if out[1].start ~= 0xFFFFFFFFFFFFFFFF or out[1].size ~= 1 or out[1].payload ~= 888 then
			return 32
		end
		if rm.lookup(&out[0], cnt4, 0xFFFFFFFFFFFFFFFF) ~= 1 then
			return 33
		end
		if rm.lookup_next(&out[0], cnt4, 0xFFFFFFFFFFFFFFFF) ~= 1 then
			return 34
		end

		// --- Vector 4b: [0, ~0) leaves 0xFFFFFFFFFFFFFFFF uncovered ---
		inputs[0].start = 0
		inputs[0].size = 0xFFFFFFFFFFFFFFFF
		inputs[0].payload = 11
		inputs[0].offset = 0
		inputs[0].priority = 1
		inputs[0].tag = 1
		desc.input_count = 1
		local cnt4b, ok4b = rm.flatten(&desc)
		if (not ok4b) or cnt4b ~= 1 then
			return 35
		end
		if rm.lookup(&out[0], cnt4b, 0xFFFFFFFFFFFFFFFF) ~= -1 then
			return 36
		end
		if rm.lookup_next(&out[0], cnt4b, 0xFFFFFFFFFFFFFFFF) ~= -1 then
			return 37
		end

		// --- Vector 4c: [0, ~0) + [~0, 2^64) matching attrs MUST NOT coalesce (u64 size overflow guard) ---
		inputs[1].start = 0xFFFFFFFFFFFFFFFF
		inputs[1].size = 1
		inputs[1].payload = 11
		inputs[1].offset = 0xFFFFFFFFFFFFFFFF
		inputs[1].priority = 1
		inputs[1].tag = 1
		desc.input_count = 2
		local cnt4c, ok4c = rm.flatten(&desc)
		if (not ok4c) or cnt4c ~= 2 then
			return 38
		end

		// --- Vector 5: Wrapping start + size and wrapping offset + size rejected ---
		inputs[0].start = 0xFFFFFFFFFFFFF000
		inputs[0].size = 0x1001
		inputs[0].offset = 0
		desc.input_count = 1
		local _, ok5a = rm.flatten(&desc)
		if ok5a then
			return 39
		end
		inputs[0].start = 0x1000
		inputs[0].size = 2
		inputs[0].offset = 0xFFFFFFFFFFFFFFFF
		local _, ok5b = rm.flatten(&desc)
		if ok5b then
			return 40
		end

		// --- Vector 6: Positive coalescing of two adjacent matching inputs ---
		inputs[0].start = 0x1000
		inputs[0].size = 0x1000
		inputs[0].payload = 50
		inputs[0].offset = 0x100
		inputs[0].priority = 3
		inputs[0].tag = 9
		inputs[1].start = 0x2000
		inputs[1].size = 0x1000
		inputs[1].payload = 50
		inputs[1].offset = 0x1100
		inputs[1].priority = 3
		inputs[1].tag = 9
		desc.input_count = 2
		local cnt6, ok6 = rm.flatten(&desc)
		if (not ok6) or cnt6 ~= 1 or out[0].size ~= 0x2000 or out[0].offset ~= 0x100 then
			return 41
		end

		// --- Vector 7: Non-coalescing on tag / priority / payload / offset mismatch / offset wrap ---
		// Tag mismatch
		inputs[1].tag = 10
		local cnt7a, ok7a = rm.flatten(&desc)
		if (not ok7a) or cnt7a ~= 2 then
			return 42
		end
		// Priority mismatch
		inputs[1].tag = 9
		inputs[1].priority = 4
		local cnt7b, ok7b = rm.flatten(&desc)
		if (not ok7b) or cnt7b ~= 2 then
			return 43
		end
		// Payload mismatch
		inputs[1].priority = 3
		inputs[1].payload = 51
		local cnt7c, ok7c = rm.flatten(&desc)
		if (not ok7c) or cnt7c ~= 2 then
			return 44
		end
		// Offset wrap boundary: [0x1000,0x1001) off=~0 + [0x1001,0x1002) off=0 must NOT merge!
		inputs[0].start = 0x1000
		inputs[0].size = 1
		inputs[0].payload = 50
		inputs[0].offset = 0xFFFFFFFFFFFFFFFF
		inputs[0].priority = 3
		inputs[0].tag = 9
		inputs[1].start = 0x1001
		inputs[1].size = 1
		inputs[1].payload = 50
		inputs[1].offset = 0
		inputs[1].priority = 3
		inputs[1].tag = 9
		local cnt7d, ok7d = rm.flatten(&desc)
		if (not ok7d) or cnt7d ~= 2 then
			return 45
		end

		return 0
	end
end
EOF

"$HY" compile --reproducible "$TMP/test_logic.hydro" -o "$TMP/test_logic.asm"
"$KY" check --target sysv_x64,aapcs64 --check-unemitted --std-pin --pin-safe "$TMP/test_logic.asm"

cat > "$TMP/driver.asm" <<EOF
import "std/host_exe.asm" as host
import "std/ds/rangemap.hydro" as rm
import "$TMP/test_logic.asm" as logic

org host.ORG_BASE

emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke logic.run_vectors
		end
	end
	ret

emit rm.text
emit logic.text

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/driver.asm" -o "$TMP/driver_x64"
chmod +x "$TMP/driver_x64"
"$KY" build --target aapcs64 "$TMP/driver.asm" -o "$TMP/driver_a64"
chmod +x "$TMP/driver_a64"

if [ "$X64_CAN_RUN" -eq 1 ]; then
    run_x64 "$TMP/driver_x64"
    echo "PASS: sysv_x64 runtime vectors (exit 0)."
fi
if [ "$A64_CAN_RUN" -eq 1 ]; then
    run_a64 "$TMP/driver_a64"
    echo "PASS: aapcs64 runtime vectors (exit 0)."
fi
echo "ALL std/ds/rangemap.hydro TESTS PASSED."
