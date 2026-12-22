#!/usr/bin/env bash
# tests/defogger/test_wb_perf_doctor.sh — Milestone 8 defogger-wb Performance & Stack-Spill Doctor Suite
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_wb_perf.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Measure Hydro's emitted code consistently, independent of the optimized
# workbench used by other suites running in parallel.
if [ -z "${WB:-}" ]; then
	WB="$TMP/defogger-wb"
	"$SAP" build --target sysv_x64 --opt none "$ROOT/tests/defogger/fixtures/workbench.asm" -o "$WB"
	chmod +x "$WB"
fi

echo "=== 1. Synthetic x86-64 & AArch64 ELF64 Binaries Triggering All 3 Perf Doctor Rules ==="
cat > "$TMP/perf_probe.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_end, mem_end=_mem_end)

align 16
tiny_leaf:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 1
		ret
	end

align 16
bad_loop:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, locals(s0: u64, s1: u64, s2: u64), align 16
			mem64[stack + frame.s0] = a0
			// Intentional PROVEN perf-stack-roundtrip: immediate store -> reload of t0
			t0 = 7
			mem64[stack + frame.s1] = t0
			t0 = mem64[stack + frame.s1]
			mem64[stack + frame.s2] = t0
		.lp:
			// >25% [sp+...] traffic inside natural loop + in-loop call to tiny_leaf
			t0 = mem64[stack + frame.s0]
			t1 = mem64[stack + frame.s1]
			t0 += t1
			mem64[stack + frame.s2] = t0
			a0 = mem64[stack + frame.s2]
			invoke tiny_leaf
			mem64[stack + frame.s0] = r0
			t0 = mem64[stack + frame.s0]
			if t0 <u 10 then
				goto .lp
			end
			r0 = mem64[stack + frame.s2]
		end
		ret
	end

align 16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		a0 = 1
		invoke bad_loop
		a0 := r0
		sys_trap sys.SYS_EXIT
	end

_end:
align 4096
_mem_end:
EOF

"$SAP" build --target sysv_x64 "$TMP/perf_probe.asm" -o "$TMP/probe_x64"
"$SAP" build --target aapcs64  "$TMP/perf_probe.asm" -o "$TMP/probe_a64"

for arch_bin in "$TMP/probe_x64" "$TMP/probe_a64"; do
	OUT=$("$WB" doctor "$arch_bin")
	python3 - "$arch_bin" "$OUT" <<'PY'
import json, sys
path, raw = sys.argv[1], sys.argv[2]
d = json.loads(raw)
rules = {f["rule"]: f["tier"] for f in d["findings"]}
assert rules.get("perf-stack-roundtrip") == "PROVEN", f"{path}: missing PROVEN perf-stack-roundtrip: {d}"
assert rules.get("perf-loop-stack-traffic") == "OBSERVED", f"{path}: missing OBSERVED perf-loop-stack-traffic: {d}"
assert rules.get("perf-hot-tiny-callee") == "OBSERVED", f"{path}: missing OBSERVED perf-hot-tiny-callee: {d}"
print(f"  PASS ({path}): detected perf-stack-roundtrip (PROVEN), perf-loop-stack-traffic (OBSERVED), perf-hot-tiny-callee (OBSERVED)")
PY
done

echo "=== 2. Self-Check: Upgraded Hydro-Compiled defogger-wb Has 0 Stack Round-Trips & 0 High-Spill Loops ==="
WB_OUT=$("$WB" doctor "$WB")
python3 - "$WB_OUT" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
rt = [f for f in d["findings"] if f["rule"] == "perf-stack-roundtrip"]
ls = [f for f in d["findings"] if f["rule"] == "perf-loop-stack-traffic"]
assert len(rt) == 0, f"defogger-wb has {len(rt)} perf-stack-roundtrip findings: {rt[:3]}"
assert len(ls) == 0, f"defogger-wb has {len(ls)} perf-loop-stack-traffic findings: {ls[:3]}"
print("  PASS: defogger-wb self-check = 0 perf-stack-roundtrip, 0 perf-loop-stack-traffic!")
PY

echo "=== ALL MILESTONE 8 DEFOGGER-WB PERF DOCTOR TESTS PASSED ==="
