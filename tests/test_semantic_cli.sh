#!/usr/bin/env bash
# tests/test_semantic_cli.sh — Verification & adversarial tests for semantically constrained Sapphire CLI:
#   Milestone 1: --only scoping (incl. typo fail-closed), --std-pin/--pin, --base-dir with stdin '-',
#                structured JSON clobber provenance (cause_file/line/symbol, actual_clobbers, peak_stack, stack_net),
#                and structured JSON assembly error metadata (error_file/line/message).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/semantic_cli.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
ok() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $*" >&2; exit 1; }

echo "=== 1. --only scoping (bare, comma, repeatable, qualified, fail-closed on typo) ==="
J_ONLY="$("$KY" check --target sysv_x64,aapcs64 --only put,get --contracts --check-unemitted --std-pin --json "$ROOT/std/ds/hashmap.asm")"
python3 - "$J_ONLY" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and len(d["results"]) == 2, d
for r in d["results"]:
    assert r["ok"] is True and r["summary"]["proven"] == 2 and r["summary"]["violated"] == 0, r
    syms = sorted(c["symbol"] for c in r["contracts"])
    assert syms == ["get", "put"], syms
    for c in r["contracts"]:
        assert "actual_clobbers" in c and isinstance(c["peak_stack"], int) and c["stack_net"] == 0, c
PY
ok

# Qualified mod.sym match + repeatable --only
J_QUAL="$("$KY" check --target sysv_x64 --only hashmap.init --only hashmap.clear --contracts --check-unemitted --json "$ROOT/std/ds/hashmap.asm")"
python3 - "$J_QUAL" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and d["summary"]["proven"] == 2, d
assert sorted(c["symbol"] for c in d["contracts"]) == ["clear", "init"], d
PY
ok

# Fail-closed when --only matches zero contracts (prevents silent false pass on typo)
set +e
J_TYPO="$("$KY" check --target sysv_x64 --only nonexistent_fn --check-unemitted --json "$ROOT/std/ds/hashmap.asm")"
RC_TYPO=$?
set -e
[ "$RC_TYPO" -ne 0 ] || fail "--only with nonexistent symbol must exit non-zero"
python3 - "$J_TYPO" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is False and d["summary"]["proven"] == 0, d
assert any(f["rule"] == "only-no-match" for f in d["findings"]), d
PY
ok

echo "=== 2. --std-pin & --pin standalone library verification ==="
cat > "$TMP/uses_pin.asm" <<'EOF'
region text
contract get_ctx
	inputs    myctx
	outputs   abi.ret0
	clobbers  none
	stack_max 0
	stack_net 0
end
get_ctx:
	do
		let r0 @ abi.ret0
		r0 = myctx
		ret
	end
end
EOF
J_PIN="$("$KY" check --target sysv_x64,aapcs64 --check-unemitted --pin myctx --contracts --json "$TMP/uses_pin.asm")"
python3 - "$J_PIN" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and len(d["results"]) == 2, d
assert all(r["summary"]["proven"] == 1 for r in d["results"]), d
PY
ok

echo "=== 3. --base-dir with stdin '-' relative imports ==="
mkdir -p "$TMP/relproj"
cat > "$TMP/relproj/helper.asm" <<'EOF'
VAL = 42
EOF
J_BDIR="$(printf 'import "helper.asm" as h\nregion text\ncontract f\n\tinputs none\n\toutputs abi.ret0\n\tclobbers none\n\tstack_max 0\n\tstack_net 0\nend\nf:\n\tdo\n\t\tlet r0 @ abi.ret0\n\t\tr0 = h.VAL\n\t\tret\n\tend\nend\nemit text\n' \
	| "$KY" check --target sysv_x64,aapcs64 --base-dir "$TMP/relproj" --contracts --json -)"
python3 - "$J_BDIR" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and len(d["results"]) == 2, d
assert all(r["summary"]["proven"] == 1 for r in d["results"]), d
PY
ok

echo "=== 4. Structured JSON clobber-origin provenance & actual stats on violation ==="
cat > "$TMP/clob_prov.asm" <<'EOF'
region text
contract clobberer
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.arg1, abi.t0, flags
	stack_max 0
	stack_net 0
end
contract caller_bug
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, flags
	stack_max 64
	stack_net 0
end
clobberer:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		a1 = 99
		r0 := a0
		ret
	end
caller_bug:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke clobberer
			r0 += a1
		end
		ret
	end
end
emit text
EOF
set +e
J_CLOB="$("$KY" check --target sysv_x64,aapcs64 --only caller_bug --json "$TMP/clob_prov.asm")"
RC_CLOB=$?
set -e
[ "$RC_CLOB" -ne 0 ] || fail "clobber violation must exit non-zero"
python3 - "$J_CLOB" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is False and len(d["results"]) == 2, d
for r in d["results"]:
    assert r["ok"] is False and r["summary"]["violated"] == 1, r
    c = r["contracts"][0]
    assert c["status"] == "violated" and c["symbol"] == "caller_bug", c
    assert c["cause_symbol"] == "clobberer", c
    assert c["cause_line"] == 27, c
    assert c["cause_file"].endswith("clob_prov.asm"), c
    assert "actual_clobbers" in c and isinstance(c["peak_stack"], int), c
PY
ok

echo "=== 5. Structured JSON assembly error metadata (single & multi-target) ==="
printf 'region text\n\tmov rax, [\nend\n' > "$TMP/syn_err.asm"
set +e
J_ERR1="$("$KY" check --target sysv_x64 --json "$TMP/syn_err.asm" 2>/dev/null)"
RC_ERR1=$?
J_ERR2="$("$KY" check --target sysv_x64,aapcs64 --json "$TMP/syn_err.asm" 2>/dev/null)"
RC_ERR2=$?
set -e
[ "$RC_ERR1" -ne 0 ] && [ "$RC_ERR2" -ne 0 ] || fail "syntax errors must exit non-zero"
python3 - "$J_ERR1" "$J_ERR2" <<'PY'
import json, sys
d1 = json.loads(sys.argv[1])
assert d1["ok"] is False and d1["error"] == "assembly failed", d1
assert d1["error_file"].endswith("syn_err.asm") and d1["error_line"] == 2 and len(d1["error_message"]) > 0, d1
d2 = json.loads(sys.argv[2])
assert d2["ok"] is False and len(d2["results"]) == 2, d2
for r in d2["results"]:
    assert r["ok"] is False and r["error_line"] == 2 and len(r["error_message"]) > 0, r
PY
ok

echo "PASS: test_semantic_cli ($PASS checks)"
