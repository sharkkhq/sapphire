#!/usr/bin/env bash
# End-to-End & Adversarial Test Suite for `sapphire serve` (Warm JSON-RPC 2.0) & Projection Editing (`project.open/apply`)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_serve_project.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Warm 'sapphire serve' JSON-RPC 2.0 & Projection Editing Suite ==="
python3 - "$SAP" "$ROOT" "$TMP" <<'PY'
import sys, os, json, time, shutil, subprocess

SAP, ROOT, TMP = sys.argv[1], sys.argv[2], sys.argv[3]

proc = subprocess.Popen(
    [SAP, "serve"],
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    cwd=ROOT,
    text=True,
    bufsize=1,
)

req_id = 0
def rpc(method, params=None):
    global req_id
    req_id += 1
    msg = {"jsonrpc": "2.0", "id": req_id, "method": method}
    if params is not None:
        msg["params"] = params
    t0 = time.perf_counter()
    proc.stdin.write(json.dumps(msg) + "\n")
    proc.stdin.flush()
    line = proc.stdout.readline()
    dt = (time.perf_counter() - t0) * 1000.0
    assert line, f"Server EOF on {method}; stderr={proc.stderr.read()}"
    resp = json.loads(line)
    assert resp.get("id") == req_id, f"ID mismatch: {resp}"
    return resp, dt

# 1. initialize + ping
r, dt = rpc("initialize")
assert "result" in r and "project.open" in r["result"]["methods"] and "fix" in r["result"]["methods"], r
r, dt_ping = rpc("ping")
assert r["result"]["pong"] is True
print(f"  PASS: initialize & ping ({dt_ping:.3f}ms)")

# 2. Warm api.search (<1ms!)
times = []
for _ in range(10):
    r, dt = rpc("api.search", {"query": "sha256"})
    assert len(r["result"]["matches"]) > 0
    times.append(dt)
times.sort()
print(f"  PASS: warm api.search sha256 ({len(r['result']['matches'])} matches, med={times[5]:.3f}ms)")

# 3. api.outline with byte spans
r, dt_out = rpc("api.outline", {"file": "src/core.asm"})
items = r["result"]["items"]
paired = [x for x in items if x["kind"] == "contract" and "body_start" in x]
assert len(paired) >= 50
print(f"  PASS: api.outline src/core.asm ({len(paired)} paired spans, {dt_out:.3f}ms)")

# 4. query.ident batch check
r, dt_qi = rpc("query.ident", {"names": ["ch", "v_ch", "fs", "s0", "good_name"]})
by_name = {x["name"]: x["ok"] for x in r["result"]["items"]}
assert by_name == {"ch": False, "v_ch": True, "fs": False, "s0": False, "good_name": True}, by_name
print(f"  PASS: query.ident batch ({dt_qi:.3f}ms)")

# 5. In-process `fix` via `sapphire serve` (zero extra process spawns!)
fix_f = os.path.join(TMP, "serve_fix.asm")
open(fix_f, "w").write("""; serve fix test
contract add_neg
    inputs abi.arg0
    outputs abi.ret0
    clobbers abi.ret0, flags
    stack_max 0
    stack_net 0
end
add_neg:
do portable
    let s0 = abi.arg0, r0 = abi.ret0
    if s0 != 0
        r0 = -s0
    else
        r0 = 0x100000
    end
    return
end
""")
r1, dt_f1 = rpc("fix", {"file": fix_f, "targets": ["sysv_x64", "aapcs64"], "write": True})
res1 = r1["result"]
assert res1["committed"] is True and res1["final_errors"] == 0 and res1["final_violations"] == 0 and res1["final_proven"] == 2, res1
# Idempotence via serve RPC!
r2, dt_f2 = rpc("fix", {"file": fix_f, "targets": ["sysv_x64", "aapcs64"], "write": True})
res2 = r2["result"]
assert res2["committed"] is False and res2["applied"] == 0 and res2["final_errors"] == 0, res2
print(f"  PASS: in-process serve fix ({dt_f1:.2f}ms) + idempotence ({dt_f2:.2f}ms)")

# 6. Caller-protection no-weakening rollback via serve `fix` RPC!
trap_f = os.path.join(TMP, "serve_trap.asm")
trap_src = """contract leaf
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.ret0
\tstack_max 0
\tstack_net 0
end
contract caller
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.arg0, abi.ret0, abi.t0, flags
\tstack_max 32
\tstack_net 0
end
leaf:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
\t\tt0 = a0
\t\tr0 := t0
\t\tret
\tend
caller:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
\t\tframe save abi.lr, align 16
\t\t\tt0 = a0
\t\t\tinvoke leaf
\t\t\tr0 += t0
\t\tend
\t\tret
\tend
"""
open(trap_f, "w").write(trap_src)
rt, dt_tr = rpc("fix", {"file": trap_f, "targets": ["sysv_x64", "aapcs64"], "fix_contracts": True, "write": True})
assert rt["result"]["rolled_back"] is True and rt["result"]["committed"] is False
assert open(trap_f).read() == trap_src
print(f"  PASS: serve fix caller-trap rollback ({dt_tr:.2f}ms)")

# 7. Projection Editing on a large real file (copy of src/compiler/syntax/ext_emit.asm) -> exact spans + round-trip idempotence!
ext_copy = os.path.join(TMP, "ext_emit_copy.asm")
shutil.copyfile(os.path.join(ROOT, "src/compiler/syntax/ext_emit.asm"), ext_copy)
orig_ext = open(ext_copy, "rb").read()
ro, dt_po = rpc("project.open", {"file": ext_copy, "symbol": "emit_bitop"})
po = ro["result"]
assert po["contract"].startswith("contract emit_bitop")
assert po["body"].startswith("emit_bitop:")
dist = abs(po["body_span"]["line"] - po["contract_span"]["line"])
assert dist > 1000, f"Expected >1000 lines apart, got {dist}"
# Lossless round-trip idempotence!
ra, dt_pa = rpc("project.apply", {
    "file": ext_copy,
    "symbol": "emit_bitop",
    "expected_file_hash": po["file_hash"],
    "view": po["view"],
    "write": True,
})
assert ra["result"]["ok"] is True and ra["result"]["changed"] is False
assert ra["result"]["file_hash"] == po["file_hash"]
assert open(ext_copy, "rb").read() == orig_ext
print(f"  PASS: large-file projection open ({dt_po:.2f}ms, contract<->body={dist}L apart) & lossless round-trip ({dt_pa:.2f}ms)")

# 8. Projection Edit + In-Process Proof-Gated auto_fix + Stale-Hash Rejection + Proof-Gate Rollback!
proj_f = os.path.join(TMP, "proj_mod.asm")
open(proj_f, "w").write("""// Module with multiple routines separated by unrelated code
// hydro: function compute(x: u64): u64
contract compute
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.ret0, flags
\tstack_max 0
\tstack_net 0
end

contract untouched
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.ret0
\tstack_max 0
\tstack_net 0
end

// Unrelated banner line that MUST stay byte-identical
compute:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tr0 := a0
\t\tret
\tend

untouched:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tr0 := a0
\t\tret
\tend
""")
ro2, _ = rpc("project.open", {"file": proj_f, "symbol": "compute"})
po2 = ro2["result"]
assert po2.get("hydro") == "function compute(x: u64): u64", po2

# Edit compute's body with deliberate syntax/ABI slips -> auto_fix repairs & proves BOTH ABIs in one RPC!
edited_body = """compute:
do portable
    let ch = abi.arg0, r0 = abi.ret0
    if ch != 0
        r0 = -ch
    else
        r0 = 0x123456
    end
    return
end
"""
ra2, dt_pe = rpc("project.apply", {
    "file": proj_f,
    "symbol": "compute",
    "expected_file_hash": po2["file_hash"],
    "body": edited_body,
    "targets": ["sysv_x64", "aapcs64"],
    "auto_fix": True,
    "require_proof": True,
    "write": True,
})
res_pa = ra2["result"]
assert res_pa["ok"] is True and res_pa["changed"] is True, res_pa
assert res_pa["file_hash"] != po2["file_hash"]
final_txt = open(proj_f).read()
assert "// Unrelated banner line that MUST stay byte-identical" in final_txt
assert "// hydro: function compute(x: u64): u64" in final_txt
assert "movi @r0, 0x123456" in final_txt and "v_ch" in final_txt
# Verify untouched routine & entire file pass dual-ABI check!
rc_chk, dt_chk = rpc("check", {"file": proj_f, "targets": ["sysv_x64", "aapcs64"]})
assert rc_chk["result"]["ok"] is True and rc_chk["result"]["proven"] == 4, rc_chk
print(f"  PASS: projection edit + in-process dual-ABI auto_fix ({dt_pe:.2f}ms) + check ({dt_chk:.2f}ms)")

# 9. Stale-Hash Concurrency Guard: submit old hash -> MUST reject without writing!
ra_stale, _ = rpc("project.apply", {
    "file": proj_f,
    "symbol": "compute",
    "expected_file_hash": po2["file_hash"],
    "body": "compute:\n\tdo\n\t\tret\n\tend\n",
    "write": True,
})
assert ra_stale["result"]["ok"] is False and "stale" in ra_stale["result"]["error"], ra_stale
assert open(proj_f).read() == final_txt
print("  PASS: stale-hash optimistic concurrency guard rejected stale write")

# 10. Proof-Gate Rollback on unfixable contract violation in project.apply!
bad_body = """compute:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
\t\tt0 = a0
\t\tr0 := t0
\t\tret
\tend
"""
ra_bad, _ = rpc("project.apply", {
    "file": proj_f,
    "symbol": "compute",
    "expected_file_hash": res_pa["file_hash"],
    "body": bad_body,
    "targets": ["sysv_x64", "aapcs64"],
    "auto_fix": True,
    "require_proof": True,
    "write": True,
})
assert ra_bad["result"]["ok"] is False and ra_bad["result"]["changed"] is False, ra_bad
assert open(proj_f).read() == final_txt
print("  PASS: proof-gate rolled back unfixable projection edit (disk untouched)")

# 11. Adversarial JSON-RPC inputs (bad method, bad params, >100KB request line -> dynamic lbuf growth!)
r_bad, _ = rpc("nonexistent.method")
assert "error" in r_bad and r_bad["error"]["code"] == -32601
r_nf, _ = rpc("project.open", {"file": proj_f, "symbol": "no_such_symbol"})
assert "error" in r_nf and r_nf["error"]["code"] == -32002
big_pad = "a" * 100000
r_big, _ = rpc("query.ident", {"names": [big_pad, "ch"]})
assert len(r_big["result"]["items"]) == 2 and r_big["result"]["items"][1]["ok"] is False
print("  PASS: adversarial JSON-RPC inputs + >100KB dynamic line growth")

# 12. 50-RPC warm stress loop + clean shutdown
t0 = time.perf_counter()
for _ in range(50):
    r, _ = rpc("api.search", {"query": "blake3"})
    assert len(r["result"]["matches"]) > 0
dt_50 = (time.perf_counter() - t0) * 1000.0
print(f"  PASS: 50 consecutive warm RPCs in {dt_50:.2f}ms ({dt_50/50:.3f}ms/RPC)")

r_sh, _ = rpc("shutdown")
assert r_sh["result"]["shutdown"] is True
proc.stdin.close()
assert proc.wait(timeout=5) == 0
print("  PASS: clean server shutdown (rc=0)")
PY

echo "=== 2. Standalone CLI 'sapphire project open/apply' E2E ==="
cp "$ROOT/tests/test_vapor_fix.sh" /dev/null
cat > "$TMP/cli_proj.asm" <<'EOF'
contract inc1
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end
inc1:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 1
		ret
	end
EOF
"$SAP" project open "$TMP/cli_proj.asm" inc1 > "$TMP/view.asm"
grep -q "// @project-contract" "$TMP/view.asm"
grep -q "// @project-body" "$TMP/view.asm"
sed 's/r0 += 1/r0 += 2/' "$TMP/view.asm" | "$SAP" project apply "$TMP/cli_proj.asm" inc1 --target sysv_x64,aapcs64 --write --json > "$TMP/apply.json"
grep -q '"ok":true' "$TMP/apply.json"
grep -q '"changed":true' "$TMP/apply.json"
grep -q 'r0 += 2' "$TMP/cli_proj.asm"
"$SAP" check --target sysv_x64,aapcs64 --lint --fmt "$TMP/cli_proj.asm" >/dev/null
echo "  PASS: CLI sapphire project open/apply round-trip + dual-ABI proof"

echo "=== ALL SERVE & PROJECTION EDITING TESTS PASSED ==="
