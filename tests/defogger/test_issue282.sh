#!/usr/bin/env bash
# Issue #282: versioned compact evidence-linked function contexts.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEFOGGER="${DEFOGGER:-${ROOT}/defogger}"
SCRATCH="$(mktemp -d /tmp/opencode/defogger_issue282.XXXXXX)"
trap 'rm -rf "${SCRATCH}"' EXIT

[[ -x "${DEFOGGER}" ]] || make -C "${ROOT}" defogger
command -v g++ >/dev/null || { echo "SKIP: g++ unavailable"; exit 0; }
command -v strip >/dev/null || { echo "SKIP: strip unavailable"; exit 0; }
command -v objcopy >/dev/null || { echo "SKIP: objcopy unavailable"; exit 0; }

cat > "${SCRATCH}/fixture.cpp" <<'EOF'
extern "C" int sink(int);
__attribute__((noinline)) float ctx_get_float(const int *p) { return static_cast<float>(p[3]); }
__attribute__((noinline)) int ctx_switch(int v) {
    switch (v) {
    case 0: return 3;
    case 1: return 5;
    case 2: return 7;
    case 9: return 11;
    default: return v;
    }
}
__attribute__((noinline)) int ctx_indirect(int (*fp)(int), int v) { return fp(v); }
EOF
if ! g++ -m32 -O1 -fno-exceptions -fno-rtti -c "${SCRATCH}/fixture.cpp" -o "${SCRATCH}/fixture.o"; then
    echo "SKIP: multilib 32-bit C++ compilation unavailable"
    exit 0
fi
strip --strip-all "${SCRATCH}/fixture.o"
objcopy --dump-section .text="${SCRATCH}/fixture.text" "${SCRATCH}/fixture.o"
readelf -h "${SCRATCH}/fixture.o" | grep -q 'Class:.*ELF32'

ORG=0x400000
"${DEFOGGER}" context "${SCRATCH}/fixture.text" "${ORG}" --arch i386 --org "${ORG}" \
    --expand instructions --limit 3 > "${SCRATCH}/cli.json"
python3 - "${SCRATCH}/cli.json" <<'PY'
import json, sys
x = json.load(open(sys.argv[1]))
assert x["schema"] == "defogger.function-context"
assert x["version"] == 1
assert x["status"] in {"complete", "partial", "unsupported"}
assert x["id"].startswith(x["image"]["digest"] + ":")
assert x["image"]["digest_algorithm"] == "fnv1a64-v1"
assert x["pagination"]["returned"] == min(3, x["pagination"]["total"])
assert x["pagination"]["next_cursor"] == (3 if x["pagination"]["total"] > 3 else None)
assert x["boundary_evidence"] and x["evidence"][0]["source"] == "decoded"
assert isinstance(x["evidence"][0]["bytes"], list)
assert len(x["evidence"][0]["bytes"]) == x["evidence"][0]["len"]
assert "typed" in x["evidence"][0]
for name in ("callers", "callees", "constants", "strings", "switches", "unknown_regions", "unknown_control_flow", "notes"):
    v = x[name]
    assert v["count"] >= v["returned"] == len(v["items"])
    assert v["cursor"] == 0
if x["status"] == "partial": assert x["unknown_regions"]["count"] or x["unknown_control_flow"]["count"]
assert x["switches"]["count"] == 0
PY

# Large raw function: bounded previews and default CLI/MCP page size.
python3 - "${SCRATCH}/large.bin" <<'PYEOF'
import sys
open(sys.argv[1], "wb").write(b"\x90" * 400 + b"\xc3")
PYEOF
"${DEFOGGER}" context "${SCRATCH}/large.bin" 0x400000 --arch x64 --org 0x400000 \
    --expand instructions > "${SCRATCH}/large-cli.json"
python3 - "${SCRATCH}/large-cli.json" <<'PYEOF'
import json, sys
x = json.load(open(sys.argv[1]))
assert x["pagination"] == {"cursor": 0, "returned": 32, "total": 401, "next_cursor": 32}
for name in ("callers", "callees", "constants", "strings", "switches", "unknown_regions", "unknown_control_flow", "notes"):
    assert x[name]["returned"] <= 32
PYEOF

# Concrete decoder-evidence regressions: no fake direct callee/switch, faithful CF.
python3 - "${SCRATCH}/opcodes.bin" <<'PYEOF'
import sys
open(sys.argv[1], "wb").write(bytes.fromhex("ff1510000000ffe00f05ccc30fb64601"))
PYEOF
"${DEFOGGER}" context "${SCRATCH}/opcodes.bin" 0x400000 --arch x64 --org 0x400000 \
    --expand instructions --limit 32 > "${SCRATCH}/opcodes.json"
python3 - "${SCRATCH}/opcodes.json" <<'PYEOF'
import json, sys
x = json.load(open(sys.argv[1]))
assert x["callees"]["count"] == 0
assert x["switches"]["count"] == 0
assert x["unknown_control_flow"]["count"] >= 2
cf = {tuple(e["bytes"]): e["cf"] for e in x["evidence"]}
assert cf[tuple(bytes.fromhex("ff1510000000"))] == "call_indirect"
assert cf[tuple(bytes.fromhex("ffe0"))] == "jump_indirect"
assert cf[tuple(bytes.fromhex("0f05"))] == "syscall"
movzx = next(e for e in x["evidence"] if e["bytes"] == list(bytes.fromhex("0fb64601")))
assert movzx["typed"][0]["access"] == "read" and movzx["typed"][0]["width"] == 1
assert movzx["immediate"] is None and movzx["memory"]["displacement"] == "0x1"
PYEOF

# CLI rejects malformed/missing context options.
for args in "--cursor" "--cursor -1" "--cursor nope" "--limit" "--limit 0" "--limit -1" "--limit bad" "--expand" "--expand bogus"; do
    if "${DEFOGGER}" context "${SCRATCH}/fixture.text" "${ORG}" --arch i386 --org "${ORG}" ${args} >/dev/null 2>&1; then
        echo "FAIL: accepted invalid context options: ${args}" >&2
        exit 1
    fi
done
if "${DEFOGGER}" context "${SCRATCH}/fixture.text" --arch x64 --org "${ORG}" >/dev/null 2>&1; then
    echo "FAIL: accepted missing context target" >&2
    exit 1
fi

"${DEFOGGER}" context "${SCRATCH}/fixture.text" "${ORG}" --arch i386 --org "${ORG}" \
    --expand instructions --cursor 999999 --limit 3 > "${SCRATCH}/end.json"
python3 - "${SCRATCH}/end.json" <<'PY'
import json, sys
x = json.load(open(sys.argv[1]))
assert x["evidence"] == []
assert x["pagination"]["cursor"] == x["pagination"]["total"]
assert x["pagination"]["next_cursor"] is None
PY

FIRST="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["pagination"]["next_cursor"])' "${SCRATCH}/cli.json")"
"${DEFOGGER}" context "${SCRATCH}/fixture.text" "${ORG}" --arch i386 --org "${ORG}" \
    --expand instructions --cursor "${FIRST}" --limit 2 > "${SCRATCH}/page2.json"
python3 - "${SCRATCH}/cli.json" "${SCRATCH}/page2.json" <<'PY'
import json, sys
a, b = map(lambda p: json.load(open(p)), sys.argv[1:])
assert a["id"] == b["id"]
assert b["pagination"]["cursor"] == a["pagination"]["next_cursor"]
assert b["pagination"]["returned"] == 2
assert b["evidence"][0]["va"] != a["evidence"][0]["va"]
PY

python3 - "${SCRATCH}/fixture.text" "${DEFOGGER}" "${SCRATCH}/mcp.jsonl" <<'PY'
import json, subprocess, sys
path, exe, out_path = sys.argv[1:]
reqs = [
    {"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"defogger_open","arguments":{"path":path,"arch":"i386","org":"0x400000"}}},
    {"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"defogger_context","arguments":{"image_id":1,"va":"0x400000","expand":"instructions","limit":3}}},
    {"jsonrpc":"2.0","id":3,"method":"tools/list","params":{}},
    {"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"defogger_context","arguments":{"image_id":1,"va":"0x400000"}}},
    {"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"defogger_context","arguments":{"image_id":1}}},
    {"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"defogger_context","arguments":{"image_id":1,"va":"0x400000","expand":"bogus"}}},
    {"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"defogger_context","arguments":{"image_id":1,"va":"0x400000","cursor":-1}}},
    {"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"defogger_context","arguments":{"image_id":1,"va":"0x400000","limit":0}}},
]
p = subprocess.run([exe, "serve", "--mcp"], input="".join(json.dumps(x)+"\n" for x in reqs), text=True, capture_output=True, check=True)
open(out_path, "w").write(p.stdout)
rows = [json.loads(line) for line in p.stdout.splitlines()]
r2 = next(x for x in rows if x.get("id") == 2)
assert not r2["result"]["isError"]
y = json.loads(r2["result"]["content"][0]["text"])
cli = json.load(open(path.rsplit('/', 1)[0] + "/cli.json"))
assert y == cli
assert any(t["name"] == "defogger_context" for t in next(x for x in rows if x.get("id") == 3)["result"]["tools"])
y4 = json.loads(next(x for x in rows if x.get("id") == 4)["result"]["content"][0]["text"])
assert y4["pagination"]["returned"] == 0 and not y4["evidence"]
for rid in (5, 6, 7, 8):
    assert next(x for x in rows if x.get("id") == rid)["error"]["code"] == -32602
PY

echo "PASS: issue #282 CLI/MCP context, stable IDs, status and pagination on stripped ELF32 fixture"
