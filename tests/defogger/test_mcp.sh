#!/usr/bin/env bash
# tests/defogger/test_mcp.sh — End-to-end & adversarial tests for pure-assembly `defogger --mcp`
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
TMP="$(mktemp -d /tmp/opencode/defogger_mcp.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

[ -x "$SAPPHIRE" ] || { echo "ERROR: sapphire not found at $SAPPHIRE" >&2; exit 1; }
[ -x "$DEFOGGER" ] || { echo "ERROR: defogger not found at $DEFOGGER" >&2; exit 1; }

echo "=== 1. Build live ptrace fixture with hostile child stdout + .defogger sidecar ==="
cat > "$TMP/prog.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/abi/linux.asm" as sys

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=text_end)

compute:
	lea rax, [rdi + rdi]
	ret

_start:
	// Emit hostile non-JSON-RPC garbage to fd 1 (STDOUT) to verify MCP stream isolation!
	mov eax, sys.SYS_WRITE
	mov edi, 1
	lea rsi, [msg_noise]
	mov edx, msg_noise_end - msg_noise
	syscall

	mov edi, 21
	call compute
	mov rbx, rax

	// Emit more stdout after compute()
	mov eax, sys.SYS_WRITE
	mov edi, 1
	lea rsi, [msg_after]
	mov edx, msg_after_end - msg_after
	syscall

	xor edi, edi
	cmp rbx, 42
	je .ok
	mov edi, 1
.ok:
	mov eax, sys.SYS_EXIT_GROUP
	syscall

msg_noise:
	byte "CHILD_STDOUT_NOISE {not json\n"
msg_noise_end:
msg_after:
	byte "CHILD_AFTER_COMPUTE\n"
msg_after_end:
align 4096
text_end:
EOF

"$SAPPHIRE" build --target sysv_x64 --defogger "$TMP/prog.defogger" "$TMP/prog.asm" -o "$TMP/prog"
chmod +x "$TMP/prog"

echo "=== 2. Run MCP protocol, live ptrace, KTR replay, guardrails & adversarial tests ==="
python3 - "$DEFOGGER" "$TMP/prog" "$TMP/prog.defogger" "$TMP/trace.ktr" <<'PY'
import json
import subprocess
import sys

defogger, prog, dfg, ktr = sys.argv[1:5]

def start_mcp(extra_args=()):
    return subprocess.Popen(
        [defogger, "--mcp", *extra_args],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )

def rpc(p, obj, crlf=False):
    raw = json.dumps(obj) if isinstance(obj, dict) else obj
    p.stdin.write(raw + ("\r\n" if crlf else "\n"))
    p.stdin.flush()

def recv(p):
    line = p.stdout.readline()
    assert line, f"unexpected EOF; stderr={p.stderr.read()!r}"
    return json.loads(line)

# ---- Session 1: Protocol, Guardrails, Live Ptrace + Hostile Child Stdout, Batch, Eval, Large Output ----
p = start_mcp(["-g", dfg])

# Blank lines + CRLF + initialize
p.stdin.write("\n   \r\n")
rpc(p, {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26", "capabilities": {}}}, crlf=True)
r = recv(p)
assert r["id"] == 1 and r["result"]["protocolVersion"] == "2025-03-26"
assert r["result"]["serverInfo"]["name"] == "defogger"

# Notification MUST produce zero response
rpc(p, {"jsonrpc": "2.0", "method": "notifications/initialized"})
rpc(p, {"jsonrpc": "2.0", "id": "str-id-42", "method": "ping"})
r = recv(p)
assert r["id"] == "str-id-42" and r["result"] == {}

# Negative integer id & null id round-trip
rpc(p, {"jsonrpc": "2.0", "id": -7, "method": "ping"})
assert recv(p)["id"] == -7

# tools/list
rpc(p, {"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
r = recv(p)
names = [t["name"] for t in r["result"]["tools"]]
assert names == ["defogger_cmd", "defogger_batch", "defogger_eval", "defogger_state"], names

# Adversarial JSON-RPC error cases (server must remain alive and responsive)
rpc(p, "{not valid json")
r = recv(p)
assert r["id"] is None and r["error"]["code"] == -32700, r

rpc(p, "[1,2,3]")
r = recv(p)
assert r["id"] is None and r["error"]["code"] == -32600, r

rpc(p, {"jsonrpc": "2.0", "id": 10, "method": "no/such/method"})
r = recv(p)
assert r["id"] == 10 and r["error"]["code"] == -32601, r

rpc(p, {"jsonrpc": "2.0", "id": 11, "method": "tools/call", "params": {"name": "no_tool", "arguments": {}}})
r = recv(p)
assert r["id"] == 11 and r["error"]["code"] == -32602, r

rpc(p, {"jsonrpc": "2.0", "id": 12, "method": "tools/call", "params": {"name": "defogger_cmd", "arguments": {"command": 123}}})
r = recv(p)
assert r["id"] == 12 and r["error"]["code"] == -32602, r

# Safety guardrails: tui, quit, live GPU blocked; offline gpu help allowed
rpc(p, {"jsonrpc": "2.0", "id": 20, "method": "tools/call", "params": {"name": "defogger_cmd", "arguments": {"command": "tui"}}})
r = recv(p)
assert r["result"]["isError"] is True and "tui" in r["result"]["content"][0]["text"]

rpc(p, {"jsonrpc": "2.0", "id": 21, "method": "tools/call", "params": {"name": "defogger_cmd", "arguments": {"command": "quit"}}})
r = recv(p)
assert r["result"]["isError"] is True and "quit" in r["result"]["content"][0]["text"]

for bad_gpu in ("gpu attach 1", "gpu capture /tmp/x", "gpu suspend", "gbreak status"):
    rpc(p, {"jsonrpc": "2.0", "id": 22, "method": "tools/call", "params": {"name": "defogger_cmd", "arguments": {"command": bad_gpu}}})
    r = recv(p)
    assert r["result"]["isError"] is True and "--allow-live-gpu" in r["result"]["content"][0]["text"], (bad_gpu, r)

rpc(p, {"jsonrpc": "2.0", "id": 23, "method": "tools/call", "params": {"name": "defogger_cmd", "arguments": {"command": "gpu help"}}})
r = recv(p)
assert r["result"]["isError"] is False, r

# Live ptrace debugging over MCP with hostile child stdout!
rpc(p, {"jsonrpc": "2.0", "id": 30, "method": "tools/call", "params": {"name": "defogger_cmd", "arguments": {"command": f"run {prog}"}}})
r = recv(p)
assert r["result"]["isError"] is False, r

rpc(p, {"jsonrpc": "2.0", "id": 31, "method": "tools/call", "params": {"name": "defogger_state", "arguments": {}}})
r = recv(p)
st = json.loads(r["result"]["content"][0]["text"])
assert st["pid"] > 0 and st["sidecar_loaded"] is True and st["allow_live_gpu"] is False, st

rpc(p, {"jsonrpc": "2.0", "id": 32, "method": "tools/call", "params": {"name": "defogger_batch", "arguments": {"commands": "break compute\ncontinue\nwhere\ndisas compute 2"}}})
r = recv(p)
txt = r["result"]["content"][0]["text"]
assert r["result"]["isError"] is False and "compute" in txt, txt

# Kscript eval & assert (pass + fail)
rpc(p, {"jsonrpc": "2.0", "id": 33, "method": "tools/call", "params": {"name": "defogger_eval", "arguments": {"expr": "reg.rdi"}}})
r = recv(p)
assert r["result"]["isError"] is False and "0x0000000000000015" in r["result"]["content"][0]["text"], r

rpc(p, {"jsonrpc": "2.0", "id": 34, "method": "tools/call", "params": {"name": "defogger_eval", "arguments": {"expr": "reg.rdi 21 =", "assert": True}}})
r = recv(p)
assert r["result"]["isError"] is False, r

rpc(p, {"jsonrpc": "2.0", "id": 35, "method": "tools/call", "params": {"name": "defogger_eval", "arguments": {"expr": "reg.rdi 99 =", "assert": True}}})
r = recv(p)
assert r["result"]["isError"] is True, r

# Resume to completion (child prints CHILD_AFTER_COMPUTE to fd 1 -> MUST NOT corrupt JSON-RPC!)
rpc(p, {"jsonrpc": "2.0", "id": 36, "method": "tools/call", "params": {"name": "defogger_cmd", "arguments": {"command": "continue"}}})
r = recv(p)
assert r["result"]["isError"] is False, r

# Unbounded large output test (>160 KiB in one response: 40x `help`)
big_batch = "\n".join(["help"] * 40)
rpc(p, {"jsonrpc": "2.0", "id": 40, "method": "tools/call", "params": {"name": "defogger_batch", "arguments": {"commands": big_batch}}})
r = recv(p)
big_txt = r["result"]["content"][0]["text"]
assert r["result"]["isError"] is False and len(big_txt) > 150000, len(big_txt)

# Batch stops on blocked command (`tui`) with isError=True
rpc(p, {"jsonrpc": "2.0", "id": 41, "method": "tools/call", "params": {"name": "defogger_batch", "arguments": {"commands": "caps\ntui\nhelp"}}})
r = recv(p)
assert r["result"]["isError"] is True and "tui" in r["result"]["content"][0]["text"], r

# KTR record + reverse-stepi over MCP
rpc(p, {"jsonrpc": "2.0", "id": 50, "method": "tools/call", "params": {"name": "defogger_cmd", "arguments": {"command": f"record {ktr} -- {prog}"}}})
r = recv(p)
assert r["result"]["isError"] is False, r

rpc(p, {"jsonrpc": "2.0", "id": 51, "method": "tools/call", "params": {"name": "defogger_batch", "arguments": {"commands": f"open {ktr}\ngoto 3\nwhen\nreverse-stepi 1\nwhen"}}})
r = recv(p)
txt = r["result"]["content"][0]["text"]
assert r["result"]["isError"] is False and "step" in txt.lower(), txt

p.stdin.close()
assert p.wait(timeout=5) == 0

# ---- Session 2: --allow-live-gpu opt-in check ----
p2 = start_mcp(["--allow-live-gpu"])
rpc(p2, {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "defogger_state", "arguments": {}}})
r = recv(p2)
st2 = json.loads(r["result"]["content"][0]["text"])
assert st2["allow_live_gpu"] is True, st2
rpc(p2, {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "defogger_cmd", "arguments": {"command": "gbreak status"}}})
r = recv(p2)
assert "--allow-live-gpu" not in r["result"]["content"][0]["text"], r
p2.stdin.close()
assert p2.wait(timeout=5) == 0

print("PASS: defogger --mcp E2E, live ptrace, KTR reverse replay, guardrails & adversarial tests")
PY
