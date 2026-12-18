#!/usr/bin/env bash
# tests/test_self_hardening_sapphire.sh — Milestone 9 Sapphire Static Self-Hardening Gates Suite
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

SAP="${SAP:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_sh_sap.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. hydro-zero-hash Lint Rule & Hard DEP0 --emit exe Rejection ==="
cat > "$TMP/bad_prov.asm" <<'EOF'
region text
	align 4
	f:
		ret
end
// @hydro-provenance v1
// @hydro-tool ver=0.1.0 commit=dev blake3=0000000000000000000000000000000000000000000000000000000000000000 target=portable
// @hydro-input kind=hydro path=foo.hydro ver=0.0.0 blake3=1111111111111111111111111111111111111111111111111111111111111111
// @hydro-provenance-end
EOF
OUT_ZH=$("$SAP" check --target sysv_x64 --lint "$TMP/bad_prov.asm" 2>&1 || true)
echo "$OUT_ZH" | grep -q "hydro-zero-hash" || { echo "FAIL: hydro-zero-hash did not fire:\n$OUT_ZH" >&2; exit 1; }

cat > "$TMP/bad_exe.asm" <<EOF
import "$TMP/bad_prov.asm" as badprov
export _start
region text, alloc, exec
	_start:
		ret
	emit badprov.text
end
EOF
if "$SAP" build --target sysv_x64 --emit exe "$TMP/bad_exe.asm" -o "$TMP/bad.exe" 2>"$TMP/bad_exe.err"; then
	echo "FAIL: --emit exe accepted all-zero @hydro-tool blake3 digest!" >&2; exit 1
fi
grep -qi "all-zero blake3" "$TMP/bad_exe.err" || { echo "FAIL: missing DEP0 zero-hash error:" >&2; cat "$TMP/bad_exe.err" >&2; exit 1; }
echo "  PASS: hydro-zero-hash lint & hard DEP0 --emit exe rejection verified!"

echo "=== 2. pack_unorm4x8 v125..v127 4-Lane OOB Rejection (and v124 Acceptance) ==="
cat > "$TMP/bad_pack.asm" <<'EOF'
shader compute s_bad, local=(8, 1, 1)
	buffer dst @ 0
	v125 = 0.5
	v126 = 0.5
	v127 = 0.5
	v0 = pack_unorm4x8(v125)
	store32 dst[v0], v0
	end_shader
end
EOF
if "$SAP" build --target sysv_x64 "$TMP/bad_pack.asm" -o "$TMP/bad_pack.bin" 2>"$TMP/bad_pack.err"; then
	echo "FAIL: pack_unorm4x8(v125) was not rejected!" >&2; exit 1
fi
grep -q "pack_unorm4x8 source vreg must be <= v124" "$TMP/bad_pack.err"

cat > "$TMP/ok_pack.asm" <<'EOF'
shader compute s_ok, local=(8, 1, 1)
	buffer dst @ 0
	v124 = 0.5
	v125 = 0.5
	v126 = 0.5
	v127 = 0.5
	v0 = pack_unorm4x8(v124)
	v1 = 0
	store32 dst[v1], v0
	end_shader
end
emit s_ok as amd_rdna3
EOF
"$SAP" build --target sysv_x64 "$TMP/ok_pack.asm" -o "$TMP/ok_pack.bin"
echo "  PASS: pack_unorm4x8 rejects v125..v127 and accepts v124!"

echo "=== 3. --intent store-reload-pair & dead-frame-slot (Zero Noise Without --intent!) ==="
cat > "$TMP/intent_probe.asm" <<'EOF'
contract probe_fn
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_net 0
end
probe_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame locals(used_v: u64, unused_v: u64, _pad_ok: u64), align 16
			t0 := a0
			mem64[stack + frame.used_v] = t0
			t0 = mem64[stack + frame.used_v]
			r0 := t0
		end
		ret
	end

// Frame with addr_stack must be exempted from dead-frame-slot (contiguous struct idiom)
contract addr_ok
	inputs    none
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_net 0
end
addr_ok:
	do
		let r0 @ abi.ret0, t0 @ abi.t0
		frame locals(buf_ptr: u64, buf_len: u64), align 16
			addr_stack @t0, frame.buf_ptr
			r0 := t0
		end
		ret
	end
EOF

# Default check --lint must have 0 findings
"$SAP" check --target sysv_x64,aapcs64 --lint "$TMP/intent_probe.asm" >/dev/null

# With --intent, BOTH store-reload-pair (on both x64 & a64) AND dead-frame-slot (only unused_v, NOT _pad_ok or buf_len!) must fire
for abi in sysv_x64 aapcs64; do
	IOUT=$("$SAP" advise --target "$abi" --intent "$TMP/intent_probe.asm" 2>&1 || true)
	echo "$IOUT" | grep -q "store-reload-pair" || { echo "FAIL ($abi): store-reload-pair missing:\n$IOUT" >&2; exit 1; }
	echo "$IOUT" | grep -q "dead-frame-slot" || { echo "FAIL ($abi): dead-frame-slot missing:\n$IOUT" >&2; exit 1; }
	echo "$IOUT" | grep -q "_pad_ok" && { echo "FAIL ($abi): _pad_ok false-positived:\n$IOUT" >&2; exit 1; }
	echo "$IOUT" | grep -q "buf_len" && { echo "FAIL ($abi): addr_stack frame buf_len false-positived:\n$IOUT" >&2; exit 1; }
done
echo "  PASS: --intent store-reload-pair & dead-frame-slot fire accurately on x64+a64 with 0 false positives!"

echo "=== ALL MILESTONE 9 SAPPHIRE SELF-HARDENING TESTS PASSED ==="
