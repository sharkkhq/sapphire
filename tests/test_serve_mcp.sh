#!/usr/bin/env bash
# Comprehensive & Adversarial Test Suite for `sapphire serve --mcp` (Stdio MCP Server + Batch JSON-RPC)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_serve_mcp.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Stdio MCP Handshake, 7-Tool Catalog, Array/Batch Ops & Adversarial Torture ==="
python3 - "$SAP" "$ROOT" "$TMP" <<'PY'
import sys, os, json, time, subprocess

SAP, ROOT, TMP = sys.argv[1], sys.argv[2], sys.argv[3]

def start_srv(args):
    return subprocess.Popen(
        [SAP, *args],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        cwd=ROOT,
        text=True,
        bufsize=1,
    )

def send_raw(p, s):
    p.stdin.write(s)
    p.stdin.flush()

def send_json(p, obj, crlf=False):
    send_raw(p, json.dumps(obj) + ("\r\n" if crlf else "\n"))

def recv(p):
    line = p.stdout.readline()
    assert line, f"Unexpected EOF; stderr={p.stderr.read()!r}"
    return json.loads(line)

def call_tool(p, req_id, name, arguments=None):
    params = {"name": name}
    if arguments is not None:
        params["arguments"] = arguments
    send_json(p, {"jsonrpc": "2.0", "id": req_id, "method": "tools/call", "params": params})
    resp = recv(p)
    assert resp.get("id") == req_id, resp
    assert "result" in resp, resp
    res = resp["result"]
    assert isinstance(res.get("content"), list) and len(res["content"]) == 1, res
    assert res["content"][0]["type"] == "text", res
    payload = json.loads(res["content"][0]["text"])
    return payload, res.get("isError", False)

# Create clean fixtures
good1 = os.path.join(TMP, "good1.asm")
open(good1, "w").write("""contract add_two
\tinputs    abi.arg0, abi.arg1
\toutputs   abi.ret0
\tclobbers  abi.ret0, flags
\tstack_max 0
\tstack_net 0
end
add_two:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 += a1
\t\tret
\tend
""")

good2 = os.path.join(TMP, "good2.asm")
open(good2, "w").write("""contract inc_one
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.ret0, flags
\tstack_max 0
\tstack_net 0
end
inc_one:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 += 1
\t\tret
\tend
""")

bad1 = os.path.join(TMP, "bad1.asm")
open(bad1, "w").write("""contract broken
\tinputs    abi.arg0
\toutputs   abi.ret0
\tclobbers  abi.ret0
\tstack_max 0
\tstack_net 0
end
broken:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
\t\tt0 = a0
\t\tr0 := t0
\t\tret
\tend
""")

# ----------------------------------------------------------------------------
# Session 1: Primary `--mcp` session
# ----------------------------------------------------------------------------
p = start_srv(["serve", "--mcp"])

# 1. Leading blank/CRLF whitespace + initialize echoing protocolVersion
send_raw(p, "\n   \r\n\t\r\n")
send_json(p, {
    "jsonrpc": "2.0",
    "id": 1,
    "method": "initialize",
    "params": {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "test", "version": "1"}},
}, crlf=True)
r = recv(p)
assert r["id"] == 1 and r["result"]["protocolVersion"] == "2025-03-26", r
assert r["result"]["capabilities"] == {"tools": {}}, r
assert r["result"]["serverInfo"]["name"] == "sapphire", r
assert r["result"]["serverInfo"]["version"] == json.loads(
    subprocess.check_output([SAP, "version", "--json"]))["sapphire_version"], r

# 2. Silent notifications (MUST emit 0 bytes!) + string & negative int IDs on ping
send_json(p, {"jsonrpc": "2.0", "method": "notifications/initialized"})
send_json(p, {"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 99}})
send_json(p, {"jsonrpc": "2.0", "id": "str-id-42", "method": "ping"})
r = recv(p)
assert r == {"jsonrpc": "2.0", "id": "str-id-42", "result": {}}, r
send_json(p, {"jsonrpc": "2.0", "id": -7, "method": "ping"})
r = recv(p)
assert r == {"jsonrpc": "2.0", "id": -7, "result": {}}, r
print("  PASS: MCP handshake, CRLF/blank tolerance, silent notifications & ID round-trip")

# 3. tools/list compact 9-tool catalog
send_json(p, {"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
r = recv(p)
tools = r["result"]["tools"]
names = [t["name"] for t in tools]
expected = [
    "sapphire_api",
    "sapphire_query",
    "sapphire_check",
    "sapphire_prove",
    "sapphire_fix",
    "sapphire_project_open",
    "sapphire_project_apply",
    "sapphire_scaffold",
    "sapphire_plan",
]
assert names == expected, names
for t in tools:
    assert t["description"] and t["inputSchema"]["type"] == "object", t
print(f"  PASS: tools/list ({len(tools)} compact tools with valid JSON Schema)")

# 4. sapphire_api: single query, batch queries[], batch files[], and combined query+files
d, err = call_tool(p, 10, "sapphire_api", {"query": "sha256"})
assert not err and len(d["matches"]) > 0, d

d, err = call_tool(p, 11, "sapphire_api", {"queries": ["sha256", "blake3", "elf64"]})
assert not err and len(d["searches"]) == 3, d
assert all(len(s["matches"]) > 0 for s in d["searches"]), d

d, err = call_tool(p, 12, "sapphire_api", {"files": ["src/cli.asm", "src/serve.asm", "no_such_file_xyz.asm"], "filter": "serve"})
assert not err and len(d["outlines"]) == 3, d
assert "items" in d["outlines"][0] and "items" in d["outlines"][1], d
assert "error" in d["outlines"][2], d

d, err = call_tool(p, 13, "sapphire_api", {"queries": ["sha256"], "files": ["src/cli.asm"]})
assert not err and len(d["searches"]) == 1 and len(d["outlines"]) == 1, d
print("  PASS: sapphire_api (single, batch queries[], batch files[], combined)")

# 5. sapphire_query: all 5 kinds (abi, ident with reasons, symbol, state, scope)
d, err = call_tool(p, 20, "sapphire_query", {"kind": "abi"})
assert not err and d == json.loads(subprocess.check_output([SAP, "inspect", "abi", "--json"])), d

d, err = call_tool(p, 21, "sapphire_query", {"kind": "abi", "targets": ["sysv_x64", "aapcs64", "win64_x64"]})
assert not err and [a["abi"] for a in d["abis"]] == ["sysv_x64", "aapcs64", "win64_x64"], d

d, err = call_tool(p, 22, "sapphire_query", {"kind": "ident", "names": ["ch", "fs", "s0", "push", "good_ident"]})
assert not err and len(d["items"]) == 5, d
by_nm = {x["name"]: x for x in d["items"]}
assert by_nm["ch"]["ok"] is False and by_nm["ch"].get("reason"), by_nm["ch"]
assert by_nm["fs"]["ok"] is False and by_nm["fs"].get("reason"), by_nm["fs"]
assert by_nm["good_ident"]["ok"] is True and "reason" not in by_nm["good_ident"], by_nm["good_ident"]

d, err = call_tool(p, 23, "sapphire_query", {"kind": "ident", "name": "x11"})
assert not err and len(d["items"]) == 1 and d["items"][0]["ok"] is False, d

d, err = call_tool(p, 24, "sapphire_query", {"kind": "symbol", "file": good1, "symbol": "add_two", "target": "aapcs64"})
assert not err and d["symbol"] == "add_two" and "contract" in d, d

d, err = call_tool(p, 25, "sapphire_query", {"kind": "state", "file": good1, "line": 12, "target": "aapcs64"})
assert not err and d["line"] == 12, d

d, err = call_tool(p, 26, "sapphire_query", {"kind": "state", "file": good1, "line": "12", "target": "sysv_x64"})
assert not err and d["line"] == 12, d

d, err = call_tool(p, 27, "sapphire_query", {"kind": "scope", "file": good1, "line": 12, "target": "aapcs64"})
assert not err and isinstance(d.get("items"), list) and len(d["items"]) >= 1, d
print("  PASS: sapphire_query (ABI registry/subset, ident+reason, symbol, state int/str, scope)")

# 6. sapphire_check: 6-ABI single file + batch files[] + inline source
all6 = ["sysv_x64", "win64_x64", "darwin_x64", "aapcs64", "win64_a64", "darwin_a64"]
d, err = call_tool(p, 30, "sapphire_check", {"file": good1, "targets": all6})
assert not err and d["ok"] is True and d["proven"] == 6 and d["errors"] == 0 and d["violations"] == 0, d

d, err = call_tool(p, 31, "sapphire_check", {"files": [good1, good2, bad1, "/tmp/opencode/no_such_999.asm"], "targets": ["sysv_x64", "aapcs64"]})
assert not err and d["ok"] is False and len(d["files"]) == 4, d
assert d["files"][0]["ok"] is True and d["files"][1]["ok"] is True, d["files"]
assert d["files"][2]["ok"] is False and d["files"][2]["violations"] >= 1, d["files"][2]
assert d["files"][3]["ok"] is False and "error" in d["files"][3], d["files"][3]
print("  PASS: sapphire_check (6-ABI single file + 4-file multi-ABI batch)")

# 7. sapphire_scaffold (all 4 kinds) -> feed scaffolded routine straight into 6-ABI sapphire_check!
d, err = call_tool(p, 40, "sapphire_scaffold", {
    "kind": "routine", "name": "sum_pair", "in": 2, "out": 1, "save": 1,
    "locals": "tmp: u64", "hydro": "fn sum_pair(a: u64, b: u64): u64",
})
assert not err and d["kind"] == "routine" and d["name"] == "sum_pair" and "contract sum_pair" in d["code"], d
d_chk, err = call_tool(p, 41, "sapphire_check", {"file": "sum_pair.asm", "source": d["code"], "targets": all6})
assert not err and d_chk["ok"] is True and d_chk["proven"] == 6, d_chk

d, err = call_tool(p, 42, "sapphire_scaffold", {"kind": "struct", "name": "Packet", "fields": "ptr:ptr,len:u64,flags:u32"})
assert not err and "assert Packet.SIZE == 24" in d["code"], d

d, err = call_tool(p, 43, "sapphire_scaffold", {"kind": "module", "name": "demo_mod", "layer": "L1", "regions": "rodata,text"})
assert not err and "module_version 1, 0, 0" in d["code"] and "region rodata" in d["code"], d

d, err = call_tool(p, 44, "sapphire_scaffold", {"kind": "contract", "file": good1, "symbol": "add_two", "target": "aapcs64"})
assert not err and d["kind"] == "contract" and "contract add_two" in d["code"], d
print("  PASS: sapphire_scaffold (routine->6-ABI check, struct, module, contract)")

# 8. sapphire_fix: repair + idempotence
fix_f = os.path.join(TMP, "mcp_fix.asm")
open(fix_f, "w").write("""; mcp fix
contract neg_or_big
    inputs abi.arg0
    outputs abi.ret0
    clobbers abi.ret0, flags
    stack_max 0
    stack_net 0
end
neg_or_big:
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
d, err = call_tool(p, 50, "sapphire_fix", {"file": fix_f, "targets": ["sysv_x64", "aapcs64"], "write": True})
assert not err and d["committed"] is True and d["final_errors"] == 0 and d["final_proven"] == 2, d
d2, err = call_tool(p, 51, "sapphire_fix", {"file": fix_f, "targets": ["sysv_x64", "aapcs64"], "write": True})
assert not err and d2["committed"] is False and d2["applied"] == 0, d2
print("  PASS: sapphire_fix (multi-ABI repair + idempotence)")

# 9. sapphire_project_open & sapphire_project_apply: ZERO NUL bytes in view header + edit + stale hash
d, err = call_tool(p, 60, "sapphire_project_open", {"file": good1, "symbol": "add_two"})
assert not err and "\x00" not in d["view"], repr(d["view"])
first_line = d["view"].splitlines()[0]
assert first_line == f"// @project-context (file={good1}, sym=add_two, hash={d['file_hash']})", repr(first_line)

da, err = call_tool(p, 61, "sapphire_project_apply", {
    "file": good1, "symbol": "add_two", "expected_file_hash": d["file_hash"],
    "view": d["view"], "targets": ["sysv_x64", "aapcs64"], "write": True,
})
assert not err and da["ok"] is True and da["changed"] is False, da

da_stale, err = call_tool(p, 62, "sapphire_project_apply", {
    "file": good1, "symbol": "add_two", "expected_file_hash": "0" * 64,
    "view": d["view"], "write": True,
})
assert not err and da_stale["ok"] is False and "stale" in da_stale["error"], da_stale
print("  PASS: sapphire_project_open (0 NUL bytes, exact header) & project_apply (proof + stale guard)")

# 10. Adversarial & Security Torture
# 10a. Malformed JSON, non-object root, unclosed object, trailing backslash at EOF
for bad_line, exp_code in [
    ("{not valid json\n", -32700),
    ("not_json\n", -32700),
    ('{"jsonrpc":"2.0","id":1,"method":"ping"\n', -32700),
    ('{"jsonrpc":"2.0","id":1,"method":"ping\\\n', -32700),
    ('{"jsonrpc":"2.0","id":1,"method":"ping","params":{"a":"foo\\"\n', -32700),
    ("[1,2,3]\n", -32600),
]:
    send_raw(p, bad_line)
    r = recv(p)
    assert r["id"] is None and r["error"]["code"] == exp_code, (bad_line, r)

# Null params + empty array params
send_json(p, {"jsonrpc": "2.0", "id": 68, "method": "tools/list", "params": None})
r = recv(p)
assert r["id"] == 68 and len(r["result"]["tools"]) == 9, r
send_json(p, {"jsonrpc": "2.0", "id": 69, "method": "tools/call", "params": {"name": "sapphire_api", "arguments": {"files": []}}})
r = recv(p)
assert r["id"] == 69 and r["error"]["code"] == -32602, r

# 10b. Missing method with id vs without id (notification)
send_json(p, {"jsonrpc": "2.0", "params": {}})  # no id -> 0 bytes!
send_json(p, {"jsonrpc": "2.0", "id": 70, "params": {}})
r = recv(p)
assert r["id"] == 70 and r["error"]["code"] == -32600, r

# 10c. Unknown method, unknown tool, raw method via tools/call, bad arguments type
send_json(p, {"jsonrpc": "2.0", "id": 71, "method": "nope/unknown"})
r = recv(p)
assert r["id"] == 71 and r["error"]["code"] == -32601, r

send_json(p, {"jsonrpc": "2.0", "id": 72, "method": "tools/call", "params": {"name": "evil_tool", "arguments": {}}})
r = recv(p)
assert r["id"] == 72 and r["error"]["code"] == -32602, r

send_json(p, {"jsonrpc": "2.0", "id": 73, "method": "tools/call", "params": {"name": "check", "arguments": {"file": good1}}})
r = recv(p)
assert r["id"] == 73 and r["error"]["code"] == -32602, r

send_json(p, {"jsonrpc": "2.0", "id": 74, "method": "tools/call", "params": {"name": "sapphire_api", "arguments": [1, 2, 3]}})
r = recv(p)
assert r["id"] == 74 and r["error"]["code"] == -32602, r

# 10d. Stdin-steal prevention: file="-" on every tool MUST reject with -32602 and NEVER hang!
for idx, (tname, targs) in enumerate([
    ("sapphire_api", {"file": "-"}),
    ("sapphire_api", {"files": ["-"]}),
    ("sapphire_query", {"kind": "symbol", "file": "-", "symbol": "x"}),
    ("sapphire_check", {"file": "-"}),
    ("sapphire_check", {"files": ["-"]}),
    ("sapphire_fix", {"file": "-"}),
    ("sapphire_fix", {}),
    ("sapphire_project_open", {"file": "-", "symbol": "x"}),
    ("sapphire_project_apply", {"file": "-", "symbol": "x"}),
    ("sapphire_scaffold", {"kind": "contract", "file": "-", "symbol": "x"}),
], start=80):
    send_json(p, {"jsonrpc": "2.0", "id": idx, "method": "tools/call", "params": {"name": tname, "arguments": targs}})
    r = recv(p)
    assert r["id"] == idx and r["error"]["code"] == -32602, (tname, targs, r)

# 10e. Invalid target ABI MUST return isError: True (never silently fall back!)
for idx, (tname, targs) in enumerate([
    ("sapphire_check", {"file": good1, "targets": ["sysv_x64", "bogus_abi_999"]}),
    ("sapphire_fix", {"file": good1, "targets": ["bogus_abi_999"]}),
    ("sapphire_query", {"kind": "abi", "targets": ["bogus_abi_999"]}),
    ("sapphire_query", {"kind": "symbol", "file": good1, "symbol": "add_two", "target": "bogus_abi_999"}),
    ("sapphire_project_apply", {"file": good1, "symbol": "add_two", "targets": ["bogus_abi_999"]}),
    ("sapphire_scaffold", {"kind": "routine", "name": "ok_rt", "target": "bogus_abi_999"}),
], start=100):
    payload, is_err = call_tool(p, idx, tname, targs)
    assert is_err is True and payload["ok"] is False and "target" in payload["error"], (tname, payload)

# 10f. UTF-8 \uXXXX escape decoding (ASCII + 2-byte + 3-byte BMP)
send_raw(p, '{"jsonrpc":"2.0","id":110,"method":"tools/call","params":{"name":"sapphire_query","arguments":{"kind":"ident","names":["\\u0063\\u0068","\\u03bb","\\u2603"]}}}\n')
r = recv(p)
payload = json.loads(r["result"]["content"][0]["text"])
assert [x["name"] for x in payload["items"]] == ["ch", "\u03bb", "\u2603"], payload
assert payload["items"][0]["ok"] is False, payload

# 10g. Unbounded large request (>150 KB inline source) & large response (>150 KB outline of src/ext.asm)
big_src = ("// " + ("A" * 100) + "\n") * 1600 + open(good1).read()
assert len(big_src) > 150000
d, err = call_tool(p, 111, "sapphire_check", {"file": "big.asm", "source": big_src, "targets": ["aapcs64"]})
assert not err and d["ok"] is True and d["proven"] == 1, d

d, err = call_tool(p, 112, "sapphire_api", {
    "queries": ["a", "e", "i", "s"],
    "files": ["src/ext.asm", "src/core.asm", "src/x86_enc.asm", "src/a64_enc.asm", "src/serve.asm", "src/advise.asm", "src/fix.asm", "src/api.asm"],
})
raw_sz = len(json.dumps(d))
assert not err and len(d["searches"]) == 4 and len(d["outlines"]) == 8 and raw_sz > 600000, (len(d["outlines"]), raw_sz)
print("  PASS: adversarial JSON-RPC, stdin-steal blocks, invalid-target rejection, UTF-8 \\uXXXX & >150KB payloads")

# 11. 200-RPC warm stress + /proc/<pid>/fd & anonymous VMA zero-leak check
def count_fds_vmas(pid):
    fds = len(os.listdir(f"/proc/{pid}/fd"))
    vmas = sum(1 for ln in open(f"/proc/{pid}/maps") if ln.rstrip().endswith(" 0"))
    return fds, vmas

# Warm up once, then snapshot baseline
call_tool(p, 199, "sapphire_query", {"kind": "symbol", "file": good1, "symbol": "add_two", "target": "aapcs64"})
fd0, vma0 = count_fds_vmas(p.pid)
t0 = time.perf_counter()
for i in range(50):
    base = 200 + i * 4
    d, e = call_tool(p, base, "sapphire_api", {"query": "sha256"})
    assert not e and len(d["matches"]) > 0
    d, e = call_tool(p, base + 1, "sapphire_query", {"kind": "symbol", "file": good1, "symbol": "add_two", "target": "aapcs64"})
    assert not e and d["symbol"] == "add_two"
    d, e = call_tool(p, base + 2, "sapphire_check", {"file": good1, "targets": ["aapcs64"]})
    assert not e and d["ok"] is True
    d, e = call_tool(p, base + 3, "sapphire_scaffold", {"kind": "routine", "name": "rt_ok", "in": 1, "out": 1})
    assert not e and d["name"] == "rt_ok"
dt_ms = (time.perf_counter() - t0) * 1000.0
fd1, vma1 = count_fds_vmas(p.pid)
assert fd1 == fd0, f"FD leak detected: {fd0} -> {fd1}"
assert vma1 <= vma0 + 2, f"Anonymous VMA/mmap leak detected: {vma0} -> {vma1}"
print(f"  PASS: 200 mixed warm MCP RPCs in {dt_ms:.1f}ms ({dt_ms/200:.2f}ms/RPC; fds={fd0}->{fd1}, anon_vmas={vma0}->{vma1})")

# Clean EOF shutdown -> rc=0, zero stray stderr!
p.stdin.close()
rc = p.wait(timeout=5)
err_out = p.stderr.read()
assert rc == 0, f"Expected rc=0 on EOF, got {rc}; stderr={err_out!r}"
assert err_out == "", f"Unexpected stderr noise during clean MCP session: {err_out!r}"
print("  PASS: clean EOF exit (rc=0) & zero stderr noise")

# ----------------------------------------------------------------------------
# Session 2: Default protocolVersion + auto-negotiation without `--mcp`
# ----------------------------------------------------------------------------
p2 = start_srv(["serve", "--mcp"])
send_json(p2, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}})
r = recv(p2)
assert r["result"]["protocolVersion"] == "2024-11-05", r
p2.stdin.close()
assert p2.wait(timeout=5) == 0

p3 = start_srv(["serve"])
send_json(p3, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26"}})
r = recv(p3)
assert r["result"]["protocolVersion"] == "2025-03-26", r
send_json(p3, {"jsonrpc": "2.0", "id": 2, "method": "ping"})
r = recv(p3)
assert r["result"] == {}, r
p3.stdin.close()
assert p3.wait(timeout=5) == 0
print("  PASS: default protocolVersion (2024-11-05) & auto-negotiated MCP mode")
PY

echo "=== ALL SAPPHIRE MCP STDIO SERVER TESTS PASSED ==="
