#!/usr/bin/env bash
# tests/test_agent_cli.sh — Verification & adversarial tests for agent-first Sapphire CLI:
#   1. Failure-focused contract diagnostics (`check` default + `--failures-only`)
#   2. Structured `--json` output across `version`, `check` (single + multi-target + syntax err), `advise` (`--explain`), `test`
#   3. Stdin `-` input (single-target, multi-target caching, empty stdin, >4 KiB large stdin)
#   4. `sapphire api` (std list, --filter, --json, module inspection, // hydro: pairing, std/ auto-resolution from /tmp, stdin `-`)
#   5. JSON escaping edge cases (quotes, backslashes, tabs, newlines, control chars) & unbounded >64 KiB output
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/agent_cli.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
ok() { PASS=$((PASS + 1)); }
fail() { echo "FAIL: $*" >&2; exit 1; }

echo "=== 1. version --json ==="
VJSON="$("$KY" version --json)"
python3 - "$VJSON" "$ROOT/version.toml" <<'PY'
import json, sys, tomllib
d = json.loads(sys.argv[1])
with open(sys.argv[2], 'rb') as f:
    versions = tomllib.load(f)['toolchain']
    assert d["sapphire_version"] == versions['sapphire'], d
assert "sysv_x64" in d["targets"] and "aapcs64" in d["targets"], d
assert len(d["binary_blake3"]) == 64, d
assert d.get("stdlib_version") == versions['stdlib'], d
assert len(d.get("stdlib_merkle", "")) == 64, d
PY
ok

echo "=== 2. Failure-focused contract diagnostics (default check & --failures-only) ==="
cat > "$TMP/mixed.asm" <<'EOF'
region text
contract good_fn
	inputs none
	outputs none
	clobbers none
	stack_max 0
	stack_net 0
end
contract bad_fn
	inputs none
	outputs abi.ret0
	clobbers none
	stack_max 0
	stack_net 0
end
good_fn:
	do
		ret
	end
bad_fn:
	do
		let t @ abi.t0
		t = 1
		ret
	end
end
emit text
EOF

# Default `check` (no --contracts) reports [contract-violation] finding and suppresses [PROVEN] noise
set +e
OUT_DEF="$("$KY" check --target sysv_x64 "$TMP/mixed.asm" 2>&1)"
RC_DEF=$?
set -e
[ "$RC_DEF" -ne 0 ] || fail "check should exit non-zero on violation"
printf '%s\n' "$OUT_DEF" | grep -qF '[contract-violation]' || fail "default check missing [contract-violation]: $OUT_DEF"
if printf '%s\n' "$OUT_DEF" | grep -qF '[PROVEN  ] mixed.good_fn'; then
	fail "default check should suppress [PROVEN] lines"
fi
ok

# `--contracts --failures-only` also suppresses [PROVEN] while reporting [VIOLATED]
set +e
OUT_FO="$("$KY" check --target sysv_x64 --contracts --failures-only "$TMP/mixed.asm" 2>&1)"
RC_FO=$?
set -e
[ "$RC_FO" -ne 0 ] || fail "--failures-only should still fail on violation"
printf '%s\n' "$OUT_FO" | grep -qF '[VIOLATED] mixed.bad_fn' || fail "--failures-only missing [VIOLATED]"
if printf '%s\n' "$OUT_FO" | grep -qF '[PROVEN  ]'; then
	fail "--failures-only emitted [PROVEN]"
fi
ok

# `--contracts` without `--failures-only` preserves full backwards-compatible table
set +e
OUT_FULL="$("$KY" check --target sysv_x64 --contracts "$TMP/mixed.asm" 2>&1)"
set -e
printf '%s\n' "$OUT_FULL" | grep -qF '[PROVEN  ] mixed.good_fn' || fail "--contracts missing [PROVEN]"
printf '%s\n' "$OUT_FULL" | grep -qF '[VIOLATED] mixed.bad_fn' || fail "--contracts missing [VIOLATED]"
ok

echo "=== 3. check & advise --json (single, multi-target, explain, syntax error) ==="
set +e
J_MIX="$("$KY" check --target sysv_x64 --json "$TMP/mixed.asm")"
RC_JMIX=$?
set -e
[ "$RC_JMIX" -ne 0 ] || fail "check --json should exit non-zero on violation"
python3 - "$J_MIX" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["target"] == "sysv_x64" and d["ok"] is False, d
assert d["summary"] == {"proven": 1, "violated": 1, "unproven": 0, "findings": 1}, d
assert len(d["contracts"]) == 1 and d["contracts"][0]["status"] == "violated" and d["contracts"][0]["symbol"] == "bad_fn", d
assert len(d["findings"]) == 1 and d["findings"][0]["rule"] == "contract-violation", d
PY
ok

# Multi-target check --json
J_MAT="$("$KY" check --target sysv_x64,aapcs64 --check-unemitted --failures-only --contracts --json "$ROOT/std/parse.hydro")"
python3 - "$J_MAT" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and len(d["results"]) == 2, d
assert [r["target"] for r in d["results"]] == ["sysv_x64", "aapcs64"], d
assert all(r["ok"] and r["summary"]["proven"] >= 10 and r["contracts"] == [] for r in d["results"]), d
PY
ok

# Syntax error in --json mode still yields valid JSON on stdout + non-zero exit
printf 'not_a_valid_directive !!!\n' > "$TMP/bad_syn.asm"
set +e
J_SYN="$("$KY" check --target sysv_x64 --json "$TMP/bad_syn.asm" 2>/dev/null)"
RC_SYN=$?
set -e
[ "$RC_SYN" -ne 0 ] || fail "syntax error should exit non-zero"
python3 - "$J_SYN" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is False and d["target"] == "sysv_x64" and "error" in d, d
PY
ok

# Advise --explain --json with guaranteed finding (std/json.hydro is now 0-finding clean)
cat > "$TMP/adv_explain.asm" <<'EOF'
f:
	mov rax, 0
	ret
EOF
J_ADV="$("$KY" advise --target sysv_x64 --explain --json "$TMP/adv_explain.asm")"
python3 - "$J_ADV" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and d["summary"]["findings"] > 0 and len(d["findings"]) == d["summary"]["findings"], d
f0 = d["findings"][0]
for k in ("file", "line", "rule", "message", "actual", "candidate", "evidence", "cost_scope"):
    assert k in f0 and isinstance(f0[k], (str, int)), (k, f0)
PY
ok

echo "=== 4. Stdin '-' input (single, multi-target caching, empty, >8 KiB) ==="
J_STDIN="$(printf 'region text\ncontract id\n\tinputs abi.arg0\n\toutputs abi.ret0\n\tclobbers none\n\tstack_max 0\n\tstack_net 0\nend\nid:\n\tdo\n\t\tlet x @ abi.arg0, r @ abi.ret0\n\t\tr := x\n\t\tret\n\tend\nend\nemit text\n' \
	| "$KY" check --target sysv_x64,aapcs64 --contracts --json -)"
python3 - "$J_STDIN" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and len(d["results"]) == 2, d
for r in d["results"]:
    assert r["ok"] is True and r["summary"]["proven"] == 1, r
    assert r["contracts"][0]["module"] == "stdin" and r["contracts"][0]["symbol"] == "id", r
PY
ok

# Empty stdin check
J_EMPTY="$(printf '' | "$KY" check --target sysv_x64 --json -)"
python3 - "$J_EMPTY" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and d["summary"]["proven"] == 0, d
PY
ok

# Large (>16 KiB) stdin exercises mmap doubling path across multi-target
{
	echo "region text"
	for i in $(seq 1 400); do
		printf '// padding comment line %04d: abcdefghijklmnopqrstuvwxyz0123456789\n' "$i"
	done
	printf 'contract big_fn\n\tinputs none\n\toutputs none\n\tclobbers none\n\tstack_max 0\n\tstack_net 0\nend\nbig_fn:\n\tdo\n\t\tret\n\tend\nend\nemit text\n'
} | "$KY" check --target sysv_x64,aapcs64 --contracts --json - | python3 -c '
import json, sys
d = json.load(sys.stdin)
assert d["ok"] is True and len(d["results"]) == 2
assert all(r["summary"]["proven"] == 1 for r in d["results"])
'
ok

echo "=== 5. sapphire test --json (pass, fail, empty) ==="
mkdir -p "$TMP/tproj"
cat > "$TMP/tproj/test_ok.asm" <<'EOF'
import "std/host_exe.asm" as host
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
cat > "$TMP/tproj/test_bad.asm" <<'EOF'
import "std/host_exe.asm" as host
org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
	do
		let r0 @ abi.ret0
		r0 = 7
		ret
	end
align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF
set +e
J_TEST="$("$KY" test "$TMP/tproj" --target sysv_x64 --json)"
RC_TEST=$?
set -e
[ "$RC_TEST" -ne 0 ] || fail "test --json should exit non-zero when a test fails"
python3 - "$J_TEST" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is False and d["summary"] == {"passed": 1, "failed": 1, "skipped": 0}, d
by_st = {t["status"]: t for t in d["tests"]}
assert by_st["pass"]["exit_code"] == 0 and by_st["fail"]["exit_code"] == 7, d
PY
ok

# Empty directory test --json
mkdir -p "$TMP/empty_tests"
J_TEMPTY="$("$KY" test "$TMP/empty_tests" --json)"
python3 - "$J_TEMPTY" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["ok"] is True and d["tests"] == [] and d["summary"]["passed"] == 0, d
PY
ok

echo "=== 6. sapphire api (std list, module inspect, // hydro:, --filter, --json, from /tmp, stdin) ==="
# Stdlib list with filter & JSON from external CWD (/tmp)
J_STDLIST="$(cd /tmp && "$KY" api --filter sha --json)"
python3 - "$J_STDLIST" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
paths = [m["path"] for m in d["modules"]]
assert "std/crypto/sha256.hydro" in paths and "std/crypto/sha512.hydro" in paths, paths
assert all("sha" in p.lower() for p in paths), paths
PY
ok

# Module inspection with std/ auto-resolution from /tmp + // hydro: pairing
J_SHA="$(cd /tmp && "$KY" api std/crypto/sha256.hydro --json)"
python3 - "$J_SHA" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["file"] == "std/crypto/sha256.hydro" and d["version"] == "1, 0, 0", d
by_name = {(it["kind"], it["name"]): it for it in d["items"]}
assert ("struct", "Sha256Ctx") in by_name, by_name.keys()
assert ("contract", "update") in by_name, by_name.keys()
assert "function update(" in by_name[("contract", "update")].get("hydro", ""), by_name[("contract", "update")]
assert any(it["kind"] == "region" and "text_shani" in it["name"] for it in d["items"]), d["items"]
PY
ok

# Case-insensitive --filter + special JSON escaping in stdin `sapphire api - --json`
J_API_STDIN="$(printf 'module_version 2, 3, 4\nenum Color\n\tRED\n\tBLUE\nend\n// hydro: function quote_test(s: *const u8): u64 // "quoted" \\ path\ncontract quote_test\n\tcallback\n\tinputs abi.arg0\n\toutputs abi.ret0\n\tclobbers flags\n\tstack_max 0\n\tstack_net 0\nend\nalias qt = quote_test\nexport qt\n' \
	| "$KY" api - --filter QUOTE --json)"
python3 - "$J_API_STDIN" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["version"] == "2, 3, 4", d
names = [it["name"] for it in d["items"]]
assert "quote_test" in names and "qt = quote_test" in names, d
ct = [it for it in d["items"] if it["kind"] == "contract"][0]
assert ct["callback"] is True and '"quoted" \\ path' in ct["hydro"], ct
PY
ok

# Large module (>100 KiB JSON) to prove unbounded output growth
"$KY" check --target sysv_x64 --contracts --json "$ROOT/src/sapphire.asm" | python3 -c '
import json, sys
raw = sys.stdin.read()
assert len(raw) > 100000, len(raw)
d = json.loads(raw)
assert d["ok"] is True and d["summary"]["proven"] >= 1200 and len(d["contracts"]) == d["summary"]["proven"], d["summary"]
'
ok

echo "PASS: test_agent_cli ($PASS checks)"
