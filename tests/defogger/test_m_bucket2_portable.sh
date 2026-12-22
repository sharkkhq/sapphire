#!/usr/bin/env bash
# End-to-End Suite for Bucket 2 Portable Hydro Modules wired into defogger-wb:
#   1. kscript (eval / assert, CLI + MCP defogger_eval)
#   2. types_dec (define / show / list / decode / clear, CLI + MCP defogger_type)
#   3. gpu_decode PM4 (CLI pm4 + MCP defogger_pm4)
#   4. gpu_decode Perfetto protobuf export (CLI perfetto + MCP defogger_perfetto)
#   5. remote GDB RSP TCP client (CLI remote + MCP defogger_remote)
# Plus 3-ABI builds (sysv_x64, aapcs64, darwin_a64) & contract proofs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_bucket2_wb.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    HOST_ABI="aapcs64"
else
    HOST_ABI="sysv_x64"
fi

echo "=== 1. Contract Proofs & 3-ABI Portable Builds (sysv_x64, aapcs64, darwin_a64) ==="
"$SAP" check --target aapcs64,sysv_x64 --check-unemitted --std-pin --pin-safe "$ROOT/tools/defogger/wb/session.asm" >/dev/null
"$SAP" build --target sysv_x64   "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb_x64"
"$SAP" build --target aapcs64    "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb_a64"
"$SAP" build --target darwin_a64 "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb_darwin"
if [ "$HOST_ABI" = "aapcs64" ]; then
    WB="$TMP/defogger-wb_a64"
else
    WB="$TMP/defogger-wb_x64"
fi
chmod +x "$WB"
echo "  PASS: session.asm 0 findings; built sysv_x64, aapcs64, darwin_a64 defogger-wb"

echo "=== 2. Build Real ELF64 Probe Binary with Known Data & Symbols ==="
cat > "$TMP/probe.asm" <<'EOF'
import "std/host_exe.asm" as exe

org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=fn_a)

fn_b:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 42
		ret
	end

fn_a:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			a0 = 7
			addr.near @t0, fn_b
			ind_call:
			invoke_ind @t0
			r0 := r0
		end
		ret
	end

align 8
sample_qword:
	qword 0x1122334455667788

align 8
sample_cstr:
	byte "hello_wb", 0

align 8
sample_c_struct:
	byte 0x42, 0, 0, 0
	dword 0xdeadbeef
	qword sample_cstr

align 8
sample_packed_be:
	byte 0x7f
	byte 0x1f, 0x90
	byte 0x01, 0x02, 0x03, 0x04

_text_end:
align exe.PAGE_SIZE
_data_start:
	qword 0
_data_end:
_mem_end:
emit exe.footer
EOF
"$SAP" build --target "$HOST_ABI" -g "$TMP/probe.defogger" "$TMP/probe.asm" -o "$TMP/probe"
echo "  PASS: built $HOST_ABI probe binary with .defogger sidecar"

echo "=== 3. E2E Bucket 2 Portable Verification (CLI + Resident MCP) ==="
python3 - "$WB" "$TMP" <<'PY'
import sys, os, json, struct, socket, threading, subprocess

WB, TMP = sys.argv[1], sys.argv[2]
PROBE = os.path.join(TMP, "probe")
SIDECAR = os.path.join(TMP, "probe.defogger")

# ---- Helper: Protobuf wire parser for Perfetto verification ----
def read_varint(buf, pos):
    val = 0
    shift = 0
    while pos < len(buf):
        b = buf[pos]
        pos += 1
        val |= (b & 0x7f) << shift
        if (b & 0x80) == 0:
            return val, pos
        shift += 7
    raise ValueError("truncated varint")

def parse_pb(buf):
    pos = 0
    fields = []
    while pos < len(buf):
        tag, pos = read_varint(buf, pos)
        fnum = tag >> 3
        wire = tag & 7
        if wire == 0:
            v, pos = read_varint(buf, pos)
            fields.append((fnum, wire, v))
        elif wire == 2:
            ln, pos = read_varint(buf, pos)
            assert pos + ln <= len(buf), f"truncated len field {fnum}: {pos}+{ln} > {len(buf)}"
            fields.append((fnum, wire, buf[pos:pos+ln]))
            pos += ln
        else:
            raise ValueError(f"unexpected wire type {wire}")
    assert pos == len(buf)
    return fields

def verify_perfetto_pb(path):
    raw = open(path, "rb").read()
    assert len(raw) > 20, f"Perfetto file too small: {len(raw)}"
    top = parse_pb(raw)
    assert len(top) >= 3 and all(f == 1 and w == 2 for f, w, _ in top), top
    saw_proc = False
    saw_counter_track = False
    saw_counter_event = False
    saw_edge_track = False
    saw_edge_event = False
    for _, _, pkt_bytes in top:
        pfields = parse_pb(pkt_bytes)
        for fnum, _, val in pfields:
            if fnum == 60:  # TrackDescriptor
                td = parse_pb(val)
                tdict = {k: v for k, _, v in td}
                if 3 in tdict:  # ProcessDescriptor
                    pd = parse_pb(tdict[3])
                    pdict = {k: v for k, _, v in pd}
                    assert pdict[1] == 1 and pdict[2] == b"probe", pdict
                    saw_proc = True
                if 8 in tdict:  # CounterDescriptor
                    saw_counter_track = True
                if tdict.get(2) == b"dyn.indirect_edges":
                    saw_edge_track = True
            elif fnum == 11:  # TrackEvent
                te = parse_pb(val)
                tedict = {k: v for k, _, v in te}
                if tedict.get(9) == 4:  # TYPE_COUNTER
                    assert tedict.get(30, 0) >= 1, tedict
                    saw_counter_event = True
                elif tedict.get(9) == 3:  # TYPE_INSTANT
                    assert b" -> " in tedict.get(23, b""), tedict
                    assert 4 in tedict, tedict
                    da = {k: v for k, _, v in parse_pb(tedict[4])}
                    assert da.get(10) == b"hits" and da.get(3, 0) >= 1, da
                    saw_edge_event = True
    assert saw_proc, "missing ProcessDescriptor"
    assert saw_counter_track and saw_counter_event, "missing hot-function counter track/event"
    assert saw_edge_track and saw_edge_event, "missing dyn.indirect_edges track/event"

# ---- Helper: Mock GDB RSP TCP server ----
def rsp_frame(payload_bytes):
    ck = sum(payload_bytes) & 0xff
    return b"$" + payload_bytes + b"#" + f"{ck:02x}".encode()

REG_HEX = "0102030405060708" * 4
MEM_HEX = "deadbeefcafebabe"

class MockRspServer:
    def __init__(self):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.sock.bind(("127.0.0.1", 0))
        self.port = self.sock.getsockname()[1]
        self.sock.listen(8)
        self.sock.settimeout(0.2)
        self.stop_ev = threading.Event()
        self.thr = threading.Thread(target=self._serve, daemon=True)
        self.thr.start()

    def _handle_conn(self, conn):
        conn.settimeout(2.0)
        buf = b""
        no_ack = False
        try:
            while True:
                data = conn.recv(4096)
                if not data:
                    break
                buf += data
                while True:
                    s = buf.find(b"$")
                    if s < 0:
                        buf = b""
                        break
                    h = buf.find(b"#", s + 1)
                    if h < 0 or h + 2 >= len(buf):
                        break
                    body = buf[s+1:h]
                    buf = buf[h+3:]
                    if not no_ack:
                        conn.sendall(b"+")
                    cmd = body.decode("ascii", errors="replace")
                    if cmd.startswith("qSupported"):
                        conn.sendall(rsp_frame(b"PacketSize=4000;QStartNoAckMode+"))
                    elif cmd == "QStartNoAckMode":
                        conn.sendall(rsp_frame(b"OK"))
                        no_ack = True
                    elif cmd == "g":
                        conn.sendall(rsp_frame(REG_HEX.encode()))
                    elif cmd.startswith("m"):
                        conn.sendall(rsp_frame(MEM_HEX.encode()))
                    elif cmd == "s":
                        conn.sendall(rsp_frame(b"T05thread:01;"))
                    elif cmd == "c":
                        conn.sendall(rsp_frame(b"W00"))
                    elif cmd == "qRcmd,70696e67":
                        conn.sendall(rsp_frame(b"4f4b"))
                    else:
                        conn.sendall(rsp_frame(b""))
        except Exception:
            pass
        finally:
            conn.close()

    def _serve(self):
        while not self.stop_ev.is_set():
            try:
                conn, _ = self.sock.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._handle_conn, args=(conn,), daemon=True).start()

    def close(self):
        self.stop_ev.set()
        self.sock.close()
        self.thr.join(timeout=2.0)

# ============================================================================
# 1. Kscript eval / assert (CLI)
# ============================================================================
r_eval = json.loads(subprocess.check_output([WB, "eval", PROBE, 'mem64(sym("sample_qword"))', "-g", SIDECAR], text=True))
assert r_eval["ok"] is True and r_eval["value"] == 0x1122334455667788 and r_eval["value_hex"] == "0x1122334455667788", r_eval

r_arith = json.loads(subprocess.check_output([WB, "eval", PROBE, "10 32 +"], text=True))
assert r_arith["ok"] is True and r_arith["value"] == 42, r_arith

r_pass = subprocess.run([WB, "assert", PROBE, 'mem64(sym("sample_qword")) 0x1122334455667788 ==', "-g", SIDECAR], capture_output=True, text=True)
assert r_pass.returncode == 0, (r_pass.returncode, r_pass.stdout, r_pass.stderr)
jp = json.loads(r_pass.stdout)
assert jp["ok"] is True and jp["is_assert"] is True and jp["passed"] is True, jp

r_fail = subprocess.run([WB, "assert", PROBE, "1 2 =="], capture_output=True, text=True)
assert r_fail.returncode == 1, (r_fail.returncode, r_fail.stdout, r_fail.stderr)
jf = json.loads(r_fail.stdout)
assert jf["ok"] is True and jf["is_assert"] is True and jf["passed"] is False and jf["value"] == 0, jf

r_err = subprocess.run([WB, "eval", PROBE, "1 +"], capture_output=True, text=True)
assert r_err.returncode == 1, (r_err.returncode, r_err.stdout, r_err.stderr)
je = json.loads(r_err.stdout)
assert je["ok"] is False and je["status_name"] == "underflow", je
print("  PASS: CLI eval & assert (sym, mem64, arithmetic, failing assert rc=1, syntax/underflow error rc=1)")

# ============================================================================
# 2. Type Registry & Typed Memory Decoder (CLI)
# ============================================================================
t_def = json.loads(subprocess.check_output([WB, "type", PROBE, "define", "Rec tag:u8 val:u32 name:cstr"], text=True))
assert t_def["name"] == "Rec" and t_def["size"] == 16 and t_def["align"] == 8 and t_def["packed"] is False, t_def
assert [f["offset"] for f in t_def["fields"]] == [0, 4, 8], t_def

t_dec_c = json.loads(subprocess.check_output([WB, "type", PROBE, "decode", "Rec tag:u8 val:u32 name:cstr", "sample_c_struct", "-g", SIDECAR], text=True))
assert t_dec_c["type"] == "Rec" and t_dec_c["size"] == 16 and t_dec_c["count"] == 1, t_dec_c
assert t_dec_c["items"][0] == {"tag": 0x42, "val": 0xdeadbeef, "name": "hello_wb"}, t_dec_c

t_dec_p = json.loads(subprocess.check_output([WB, "type", PROBE, "decode", "Pkt packed be tag:u8 port:u16 magic:u32", "sample_packed_be", "-g", SIDECAR], text=True))
assert t_dec_p["type"] == "Pkt" and t_dec_p["size"] == 7, t_dec_p
assert t_dec_p["items"][0] == {"tag": 0x7f, "port": 8080, "magic": 0x01020304}, t_dec_p
print("  PASS: CLI type define & inline decode (C-layout + cstr + packed + be)")

# ============================================================================
# 3. AMD PM4 Command Buffer Decoder (CLI)
# ============================================================================
pm4_path = os.path.join(TMP, "sample.pm4")
pm4_words = [
    (3 << 30) | (1 << 16) | (0x76 << 8), 0x200, 0x12345678,        # SET_SH_REG (count=2)
    (3 << 30) | (2 << 16) | (0x15 << 8), 8, 4, 1,                  # DISPATCH_DIRECT (count=3)
    (3 << 30) | (0 << 16) | (0x2d << 8), 36,                       # DRAW_INDEX_AUTO (count=1)
    (3 << 30) | (0 << 16) | (0x49 << 8), 0,                        # RELEASE_MEM (count=1)
    (2 << 30),                                                     # Type-2 NOP filler
]
open(pm4_path, "wb").write(struct.pack(f"<{len(pm4_words)}I", *pm4_words))

j_pm4 = json.loads(subprocess.check_output([WB, "pm4", pm4_path], text=True))
assert j_pm4["packets"] == 5 and j_pm4["reg_writes"] == 1 and j_pm4["dispatches"] == 1 and j_pm4["draws"] == 1 and j_pm4["syncs"] == 1 and j_pm4["truncated"] is False, j_pm4
assert [it["name"] for it in j_pm4["items"]] == ["SET_SH_REG", "DISPATCH_DIRECT", "DRAW_INDEX_AUTO", "RELEASE_MEM", "NOP"], j_pm4
assert "x=8 y=4 z=1" in j_pm4["items"][1]["detail"] and "index_count=36" in j_pm4["items"][2]["detail"], j_pm4

j_pm4_lim = json.loads(subprocess.check_output([WB, "pm4", pm4_path, "--limit", "2"], text=True))
assert j_pm4_lim["packets"] == 5 and len(j_pm4_lim["items"]) == 2, j_pm4_lim
print("  PASS: CLI pm4 decode (5 packets, SET_SH_REG/DISPATCH_DIRECT/DRAW_INDEX_AUTO/RELEASE_MEM/NOP, --limit)")

# ============================================================================
# 4. Perfetto Protobuf Export (CLI)
# ============================================================================
syms = json.loads(subprocess.check_output([WB, "inspect", PROBE, "symbols", "-g", SIDECAR], text=True))
sym_va = {s["name"]: s["va"] for s in syms["symbols"]}
va_a, va_ind, va_b = sym_va["fn_a"], sym_va["ind_call"], sym_va["fn_b"]
trace_path = os.path.join(TMP, "trace.jsonl")
with open(trace_path, "w") as tf:
    tf.write(json.dumps({"kind": "insn", "pc": va_a, "actor": 1}) + "\n")
    tf.write(json.dumps({"kind": "insn", "pc": va_ind, "actor": 1}) + "\n")
    tf.write(json.dumps({"kind": "insn", "pc": va_b, "actor": 1}) + "\n")

pf_cli = os.path.join(TMP, "out_cli.perfetto")
j_pf = json.loads(subprocess.check_output([WB, "perfetto", PROBE, trace_path, pf_cli, "-g", SIDECAR], text=True))
assert j_pf["ok"] is True and j_pf["path"] == pf_cli and j_pf["bytes"] > 20 and j_pf["edges"] >= 1, j_pf
verify_perfetto_pb(pf_cli)

bad_pf = subprocess.run([WB, "perfetto", PROBE, trace_path, "-", "-g", SIDECAR], capture_output=True, text=True)
assert bad_pf.returncode == 2, bad_pf.returncode
print("  PASS: CLI perfetto export verified by protobuf wire parser & rejects '-' path")

# ============================================================================
# 5. Live TCP Remote GDB RSP Client (CLI + MCP)
# ============================================================================
srv = MockRspServer()
host_spec = f"127.0.0.1:{srv.port}"
try:
    j_regs = json.loads(subprocess.check_output([WB, "remote", host_spec, "regs"], text=True))
    assert j_regs["ok"] is True and j_regs["no_ack_mode"] is True and j_regs["reply"] == REG_HEX, j_regs

    j_mem = json.loads(subprocess.check_output([WB, "remote", host_spec, "mem", "0x401000", "8"], text=True))
    assert j_mem["ok"] is True and j_mem["reply"] == MEM_HEX, j_mem

    j_step = json.loads(subprocess.check_output([WB, "remote", host_spec, "step"], text=True))
    assert j_step["ok"] is True and j_step["reply"] == "T05thread:01;" and j_step["stop_kind"] == 1 and j_step["stop_code"] == 5, j_step

    j_cont = json.loads(subprocess.check_output([WB, "remote", host_spec, "cont"], text=True))
    assert j_cont["ok"] is True and j_cont["reply"] == "W00" and j_cont["stop_kind"] == 2 and j_cont["stop_code"] == 0, j_cont

    j_cmd = json.loads(subprocess.check_output([WB, "remote", host_spec, "cmd", "qRcmd,70696e67"], text=True))
    assert j_cmd["ok"] is True and j_cmd["reply"] == "4f4b", j_cmd
    print("  PASS: CLI remote TCP GDB RSP (regs, mem, step->T05, cont->W00, cmd)")

    # ========================================================================
    # 6. Resident MCP Server: All 5 New Tools (30 total)
    # ========================================================================
    p = subprocess.Popen([WB, "serve", "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1)
    def send(obj):
        p.stdin.write(json.dumps(obj) + "\n")
        p.stdin.flush()
    def recv():
        ln = p.stdout.readline()
        assert ln, f"EOF; stderr={p.stderr.read()!r}"
        return json.loads(ln)
    def tool(rid, name, args):
        send({"jsonrpc": "2.0", "id": rid, "method": "tools/call", "params": {"name": name, "arguments": args}})
        r = recv()
        assert r["id"] == rid and "result" in r, r
        return json.loads(r["result"]["content"][0]["text"]), r["result"]["isError"]

    send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26"}})
    assert recv()["result"]["serverInfo"]["name"] == "defogger-wb"
    send({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    tools_list = [t["name"] for t in recv()["result"]["tools"]]
    assert len(tools_list) == 31, (len(tools_list), tools_list)
    for tname in ("defogger_context", "defogger_eval", "defogger_type", "defogger_pm4", "defogger_perfetto", "defogger_remote"):
        assert tname in tools_list, tools_list

    # Open probe & pm4 into resident session
    o_probe, e = tool(10, "defogger_open", {"path": PROBE, "sidecar": SIDECAR})
    assert not e, o_probe
    pid = o_probe["image_id"]
    o_pm4, e = tool(11, "defogger_open", {"path": pm4_path})
    assert not e, o_pm4
    pm4_id = o_pm4["image_id"]

    # MCP defogger_eval
    ev1, e = tool(20, "defogger_eval", {"image_id": pid, "expr": 'mem64(sym("sample_qword"))'})
    assert not e and ev1["value"] == 0x1122334455667788, ev1
    ev2, e = tool(21, "defogger_eval", {"image_id": pid, "expr": 'mem64(sym("sample_qword")) 0x1122334455667788 ==', "assert": True})
    assert not e and ev2["passed"] is True, ev2
    ev3, e = tool(22, "defogger_eval", {"image_id": pid, "expr": "1 2 ==", "assert": True})
    assert e is True and ev3["passed"] is False and ev3["is_assert"] is True, ev3

    # MCP defogger_type
    td1, e = tool(30, "defogger_type", {"image_id": pid, "op": "define", "spec": "Rec tag:u8 val:u32 name:cstr"})
    assert not e and td1["size"] == 16, td1
    td2, e = tool(31, "defogger_type", {"image_id": pid, "op": "define", "spec": "Pkt packed be tag:u8 port:u16 magic:u32"})
    assert not e and td2["size"] == 7, td2
    tl, e = tool(32, "defogger_type", {"image_id": pid, "op": "list"})
    assert not e and tl["count"] == 2, tl
    ts, e = tool(33, "defogger_type", {"image_id": pid, "op": "show", "name": "Rec"})
    assert not e and ts["align"] == 8, ts
    tdec1, e = tool(34, "defogger_type", {"image_id": pid, "op": "decode", "name": "Rec", "symbol": "sample_c_struct"})
    assert not e and tdec1["items"][0] == {"tag": 0x42, "val": 0xdeadbeef, "name": "hello_wb"}, tdec1
    tdec2, e = tool(35, "defogger_type", {"image_id": pid, "op": "decode", "name": "Pkt", "symbol": "sample_packed_be"})
    assert not e and tdec2["items"][0] == {"tag": 0x7f, "port": 8080, "magic": 0x01020304}, tdec2
    tc, e = tool(36, "defogger_type", {"image_id": pid, "op": "clear"})
    assert not e and tc["count"] == 0, tc
    tl2, e = tool(37, "defogger_type", {"image_id": pid, "op": "list"})
    assert not e and tl2["count"] == 0, tl2

    # MCP defogger_pm4
    mp4, e = tool(40, "defogger_pm4", {"image_id": pm4_id, "limit": 10})
    assert not e and mp4["packets"] == 5 and mp4["dispatches"] == 1 and mp4["draws"] == 1, mp4

    # MCP defogger_correlate + defogger_perfetto
    mc, e = tool(50, "defogger_correlate", {"image_id": pid, "trace_path": trace_path})
    assert not e, mc
    pf_mcp = os.path.join(TMP, "out_mcp.perfetto")
    mpf, e = tool(51, "defogger_perfetto", {"image_id": pid, "out_path": pf_mcp})
    assert not e and mpf["ok"] is True and mpf["bytes"] > 20, mpf
    verify_perfetto_pb(pf_mcp)

    # MCP defogger_remote
    mr1, e = tool(60, "defogger_remote", {"host": host_spec, "cmd": "regs"})
    assert not e and mr1["reply"] == REG_HEX and mr1["no_ack_mode"] is True, mr1
    mr2, e = tool(61, "defogger_remote", {"host": host_spec, "cmd": "mem", "addr": "0x401000", "len": 8})
    assert not e and mr2["reply"] == MEM_HEX, mr2
    mr3, e = tool(62, "defogger_remote", {"host": host_spec, "cmd": "step"})
    assert not e and mr3["reply"] == "T05thread:01;" and mr3["stop_kind"] == 1 and mr3["stop_code"] == 5, mr3
    mr4, e = tool(63, "defogger_remote", {"host": host_spec, "cmd": "raw", "raw": "qRcmd,70696e67"})
    assert not e and mr4["reply"] == "4f4b", mr4

    p.stdin.close()
    assert p.wait(timeout=5) == 0 and p.stderr.read() == ""
    print("  PASS: Resident MCP (31 tools: defogger_eval, defogger_type, defogger_pm4, defogger_perfetto, defogger_remote)")
finally:
    srv.close()
PY

echo "=== ALL BUCKET 2 PORTABLE DEFOGGER-WB TESTS PASSED ==="
