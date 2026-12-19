#!/usr/bin/env bash
# tests/defogger/test_m5_m6_m7_evolution.sh — Comprehensive E2E Suite for Milestones 5, 6, and 7:
#   M5: Dynamic-to-Static Trace Correlation (KTR v1 Columnar + LZ4 + JSONL, CLI & Resident MCP)
#   M6: Transactional Binary Rewriting, Code-Cave Trampolines, Undo/Redo, Live SemIR Diff & Commit
#   M7: Verified Remediation (Advisor -> Unown SMT Proof Gate -> Sapphire Emission -> Transactional Rewrite)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
WB="${WB:-$ROOT/defogger-wb}"
UNOWN="${UNOWN:-/home/sky/Projects/unown/build/unown}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_m5_m6_m7.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    HOST_ABI="aapcs64"
else
    HOST_ABI="sysv_x64"
fi

if [ ! -x "$WB" ]; then
    "$SAP" build --target "$HOST_ABI" "$ROOT/tools/defogger/wb/main.asm" -o "$WB"
    chmod +x "$WB"
fi

if [ ! -x "$UNOWN" ]; then
    echo "ERROR: Unown SMT solver not found at $UNOWN" >&2
    exit 1
fi

echo "=== 1. Build Dual-Arch (sysv_x64 + aapcs64) Probes for M5, M6, and M7 ==="
python3 - "$SAP" "$WB" "$UNOWN" "$HOST_ABI" "$TMP" <<'PY'
import json
import os
import struct
import subprocess
import sys

SAP, WB, UNOWN, HOST_ABI, TMP = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]

def run_json(cmd):
    out = subprocess.check_output(cmd, text=True)
    return json.loads(out)

# ---------------------------------------------------------------------------
# Build dual-arch probe binary for M5 (Correlate) & M6 (Rewrite)
# Includes:
#   - target_add(a0, a1) -> a0 + a1 (used as indirect call target & branch target)
#   - target_sub(a0, a1) -> a0 - a1 (alternative branch target)
#   - cold_func(a0)      -> a0 + 99 (never hit in trace)
#   - dispatch_ind(a0, a1, fn_ptr) -> indirect call + memory load/store
#   - patch_target(a0)   -> 5B+ instruction on x64 / 4B on a64 for trampoline + branch + arithmetic
#   - 64-byte zero-filled code cave in .text after last function
# ---------------------------------------------------------------------------
probe_m56_asm = os.path.join(TMP, "probe_m56.asm")
open(probe_m56_asm, "w").write("""import "std/host_exe.asm" as exe

org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=main_entry)

target_add:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 += a1
\t\tret
\tend

target_sub:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 -= a1
\t\tret
\tend

cold_func:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 += 99
\t\tret
\tend

dispatch_ind:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
\t\tframe save abi.lr, locals(slot: u64), align 16
\t\t\tmem64[stack + frame.slot] = a0
\t\t\tt0 = mem64[stack + frame.slot]
\t\t\ta0 := t0
\t\t\tinvoke_ind @a2
\t\tend
\t\tret
\tend

patch_arith:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tr0 := a0
\t\tif_arch x86
\t\t\tadd rax, 0
\t\t\tcmp rax, 0
\t\t\tmov eax, 42
\t\telse
\t\t\tadd x0, x0, #0
\t\t\tmovz x0, #42
\t\tend
\t\tret
\tend

main_entry:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
\t\tframe save abi.lr, align 16
\t\t\ta0 = 10
\t\t\ta1 = 5
\t\t\tinvoke target_add
\t\t\ta0 := r0
\t\t\tinvoke patch_arith
\t\tend
\t\tret
\tend

align 16
_code_cave:
\tfill 64, 0
_text_end:

align exe.PAGE_SIZE
_data_start:
\tbyte "hello_correlate_rodata", 0
\talign 8
\tqword 0
_data_end:
_mem_end:
emit exe.footer
""")

bins_m56 = {}
for abi, tag in (("sysv_x64", "x64"), ("aapcs64", "a64")):
    bpath = os.path.join(TMP, f"probe_m56_{tag}")
    spath = bpath + ".defogger"
    subprocess.run([SAP, "build", "--target", abi, "-g", spath, probe_m56_asm, "-o", bpath], check=True)
    os.chmod(bpath, 0o755)
    bins_m56[tag] = (bpath, spath)

# Helper: build a real KTR v1 columnar + LZ4 trace for a given binary
def lz4_compress_block(src: bytes) -> bytes:
    # Real LZ4 block encoder with simple 4-byte match search + literal fallback
    out = bytearray()
    n = len(src)
    i = 0
    lit_start = 0
    ht = {}
    while i < n:
        match_off = 0
        match_len = 0
        if i + 4 <= n - 5:
            key = src[i:i+4]
            prev = ht.get(key)
            ht[key] = i
            if prev is not None and 0 < (i - prev) <= 65535:
                ml = 4
                while i + ml < n - 5 and src[prev + ml] == src[i + ml]:
                    ml += 1
                match_off = i - prev
                match_len = ml
        if match_len >= 4:
            lit_len = i - lit_start
            ml_code = match_len - 4
            tok = ((min(lit_len, 15) << 4) | min(ml_code, 15))
            out.append(tok)
            if lit_len >= 15:
                rem = lit_len - 15
                while rem >= 255:
                    out.append(255)
                    rem -= 255
                out.append(rem)
            out.extend(src[lit_start:i])
            out.extend(struct.pack("<H", match_off))
            if ml_code >= 15:
                rem = ml_code - 15
                while rem >= 255:
                    out.append(255)
                    rem -= 255
                out.append(rem)
            i += match_len
            lit_start = i
        else:
            i += 1
    # Final literal sequence (no match)
    lit_len = n - lit_start
    out.append(min(lit_len, 15) << 4)
    if lit_len >= 15:
        rem = lit_len - 15
        while rem >= 255:
            out.append(255)
            rem -= 255
        out.append(rem)
    out.extend(src[lit_start:n])
    return bytes(out)

def encode_uleb128(v: int) -> bytes:
    out = bytearray()
    while True:
        b = v & 0x7f
        v >>= 7
        if v:
            out.append(b | 0x80)
        else:
            out.append(b)
            break
    return bytes(out)

def encode_zigzag(delta: int) -> int:
    # signed 64-bit delta -> unsigned zigzag
    delta &= 0xffffffffffffffff
    if delta & (1 << 63):
        return ((~delta & 0xffffffffffffffff) << 1) | 1
    return (delta << 1) & 0xffffffffffffffff

def build_ktr_v1(col_events, lz4_events) -> bytes:
    # File header: 128 bytes
    fhdr = bytearray(128)
    struct.pack_into("<IHHI", fhdr, 0, 0x3152544b, 1, 0, 128)

    chunks = bytearray()

    # Chunk 1: Columnar batch (codec=3) using RAW, RLE, and VARINT_DELTA
    if col_events:
        n = len(col_events)
        # 10 columns: 0=kind(u16 RLE), 1=eflags(u16 RAW), 2=seq(u64 VARINT_DELTA),
        # 3=tick(u64 VARINT_DELTA), 4=actor(u32 RLE), 5=asid(u32 RLE),
        # 6=pc(u64 VARINT_DELTA), 7=addr(u64 RAW), 8=val(u64 RAW), 9=aux(u64 RAW)
        cols = []
        # col 0: RLE u16
        c0 = bytearray()
        i = 0
        while i < n:
            v = col_events[i][0]
            j = i + 1
            while j < n and col_events[j][0] == v:
                j += 1
            c0.extend(encode_uleb128(j - i))
            c0.extend(struct.pack("<H", v))
            i = j
        cols.append((0, 1, bytes(c0)))
        # col 1: RAW u16
        cols.append((1, 0, b"".join(struct.pack("<H", e[1]) for e in col_events)))
        # col 2, 3, 6: VARINT_DELTA u64
        for cid, idx in ((2, 2), (3, 3), (6, 6)):
            cb = bytearray()
            prev = col_events[0][idx]
            cb.extend(struct.pack("<Q", prev))
            for k in range(1, n):
                cur = col_events[k][idx]
                delta = (cur - prev) & 0xffffffffffffffff
                cb.extend(encode_uleb128(encode_zigzag(delta)))
                prev = cur
            cols.append((cid, 2, bytes(cb)))
        # col 4, 5: RLE u32
        for cid, idx in ((4, 4), (5, 5)):
            cb = bytearray()
            i = 0
            while i < n:
                v = col_events[i][idx]
                j = i + 1
                while j < n and col_events[j][idx] == v:
                    j += 1
                cb.extend(encode_uleb128(j - i))
                cb.extend(struct.pack("<I", v))
                i = j
            cols.append((cid, 1, bytes(cb)))
        # col 7, 8, 9: RAW u64
        for cid, idx in ((7, 7), (8, 8), (9, 9)):
            cols.append((cid, 0, b"".join(struct.pack("<Q", e[idx]) for e in col_events)))
        cols.sort(key=lambda x: x[0])

        batch = bytearray(176)
        struct.pack_into("<IHHII", batch, 0, n, 10, 0, 0, 0)
        off = 176
        body = bytearray()
        for cid, codec, data in cols:
            struct.pack_into("<HHIII", batch, 16 + cid * 16, cid, codec, off, len(data), 0)
            body.extend(data)
            off += len(data)
        pay = bytes(batch) + bytes(body)
        chdr = bytearray(96)
        struct.pack_into("<IHHHH", chdr, 0, 0x4352544b, 96, 7, 3, 0)
        struct.pack_into("<QQ", chdr, 64, len(pay), n * 64)
        chunks.extend(chdr)
        chunks.extend(pay)
        pad = (-len(pay)) & 7
        chunks.extend(b"\x00" * pad)

    # Chunk 2: LZ4 chunk (codec=4, Case A: u32 num_events + LZ4 block of raw 64B KtrEv)
    if lz4_events:
        raw_evs = bytearray()
        for e in lz4_events:
            # KtrEv: kind(u16), eflags(u16), source_id(u32), seq(u64), tick(u64),
            # actor(u32), asid(u32), pc(u64), addr(u64), val(u64), aux(u64)
            raw_evs.extend(struct.pack("<HHIQQIIQQQQ", e[0], e[1], 0, e[2], e[3], e[4], e[5], e[6], e[7], e[8], e[9]))
        comp = lz4_compress_block(bytes(raw_evs))
        pay = struct.pack("<I", len(lz4_events)) + comp
        chdr = bytearray(96)
        struct.pack_into("<IHHHH", chdr, 0, 0x4352544b, 96, 7, 4, 0)
        struct.pack_into("<QQ", chdr, 64, len(pay), len(raw_evs))
        chunks.extend(chdr)
        chunks.extend(pay)
        pad = (-len(pay)) & 7
        chunks.extend(b"\x00" * pad)

    # END chunk
    ehdr = bytearray(96)
    struct.pack_into("<IHHHH", ehdr, 0, 0x4352544b, 96, 15, 0, 0)
    chunks.extend(ehdr)
    return bytes(fhdr) + bytes(chunks)

# ===========================================================================
# TEST SUITE 1: M5 Correlate (CLI + Resident MCP, KTR v1 Columnar+LZ4 & JSONL)
# ===========================================================================
print("=== 2. M5 Correlate (KTR v1 Columnar+LZ4 & JSONL, CLI & MCP, x86-64 & AArch64) ===")
for tag in ("x64", "a64"):
    bpath, spath = bins_m56[tag]
    dis_ind = run_json([WB, "disas", bpath, "dispatch_ind", "20", "-g", spath])
    insns = dis_ind["instructions"]
    ind_call_va = None
    mem_va = None
    for ins in insns:
        if ins["cf"] == 4:
            ind_call_va = int(ins["va"], 16)
        if ("ldr" in ins["text"] or "str" in ins["text"]) and mem_va is None:
            mem_va = int(ins["va"], 16)
    assert ind_call_va is not None and mem_va is not None, (tag, insns)

    syms = run_json([WB, "symbols", bpath, "-g", spath])["symbols"]
    sym_map = {s["name"]: int(s["va"], 16) for s in syms}
    target_add_va = sym_map["target_add"]
    target_sub_va = sym_map["target_sub"]
    dispatch_va = sym_map["dispatch_ind"]

    strs = run_json([WB, "strings", bpath, "-g", spath])["strings"]
    ro_str_va = next(int(s["va"], 16) for s in strs if "hello_correlate_rodata" in s["text"])

    # Columnar chunk: 3 indirect calls dispatch_ind -> target_add, plus hot insn hits
    col_evs = [
        (1, 0, 1, 10, 1, 1, dispatch_va, 0, 0, 0),
        (1, 0, 2, 11, 1, 1, ind_call_va, 0, 0, 0),
        (1, 0, 3, 12, 1, 1, target_add_va, 0, 0, 0),
        (1, 0, 4, 13, 1, 1, ind_call_va, 0, 0, 0),
        (1, 0, 5, 14, 1, 1, target_add_va, 0, 0, 0),
    ]
    # LZ4 chunk: 1 more indirect call -> target_sub + 2 mem accesses (rodata string + stack)
    lz4_evs = [
        (1, 0, 6, 15, 1, 1, ind_call_va, 0, 0, 0),
        (1, 0, 7, 16, 1, 1, target_sub_va, 0, 0, 0),
        (3, 0, 8, 17, 1, 1, mem_va, ro_str_va, 0x41424344, 8),
        (3, 0x0100, 9, 18, 1, 1, mem_va, ro_str_va, 0x41424345, 8),
    ]
    ktr_path = os.path.join(TMP, f"trace_{tag}.ktr")
    open(ktr_path, "wb").write(build_ktr_v1(col_evs, lz4_evs))

    # CLI correlate on KTR v1
    c_cli = run_json([WB, "correlate", bpath, ktr_path, "--apply", "--limit", "50", "-g", spath])
    assert c_cli["total_events"] == 9 and c_cli["insn_events"] == 7 and c_cli["mem_events"] == 2, (tag, c_cli)
    assert c_cli["resolved_indirect"] == 1 and c_cli["hot_funcs"] >= 3, (tag, c_cli)
    edges = {(e["from"], e["to_name"], e["kind"]): e["hits"] for e in c_cli["dynamic_edges"]}
    assert edges.get((hex(ind_call_va), "target_add", "dyn_call")) == 2, (tag, edges)
    assert edges.get((hex(ind_call_va), "target_sub", "dyn_call")) == 1, (tag, edges)
    hot_names = {h["name"] for h in c_cli["hot_functions"]}
    assert "dispatch_ind" in hot_names and "target_add" in hot_names and "cold_func" not in hot_names, (tag, hot_names)
    assert len(c_cli["type_hints"]) == 1 and "OBSERVED *const char" in c_cli["type_hints"][0]["type"], (tag, c_cli["type_hints"])

    # JSONL trace
    jsonl_lines = "\n".join([
        json.dumps({"kind": "insn", "pc": hex(ind_call_va), "actor": 1}),
        json.dumps({"kind": "insn", "pc": hex(target_add_va), "actor": 1}),
        json.dumps({"kind": "mem", "pc": hex(mem_va), "addr": hex(ro_str_va), "value": "0x1234", "size": 8}),
    ]) + "\n"
    jsonl_path = os.path.join(TMP, f"trace_{tag}.jsonl")
    open(jsonl_path, "w").write(jsonl_lines)
    c_jsonl = run_json([WB, "correlate", bpath, jsonl_path, "-g", spath])
    assert c_jsonl["total_events"] == 3 and c_jsonl["resolved_indirect"] == 1, (tag, c_jsonl)

    # Resident MCP correlate + decompiler comment injection check!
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

    op, err = tool(1, "defogger_open", {"path": bpath, "sidecar": spath})
    assert not err
    iid = op["image_id"]

    # Reject "-" and "" trace_path
    send({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": "defogger_correlate", "arguments": {"image_id": iid, "trace_path": "-"}}})
    assert recv()["error"]["code"] == -32602
    send({"jsonrpc": "2.0", "id": 3, "method": "tools/call", "params": {"name": "defogger_correlate", "arguments": {"image_id": iid, "trace_path": ""}}})
    assert recv()["error"]["code"] == -32602

    # Ingest KTR v1 via trace_path with apply=True
    mc, err = tool(4, "defogger_correlate", {"image_id": iid, "trace_path": ktr_path, "apply": True})
    assert not err and mc["resolved_indirect"] == 1 and mc["total_events"] == 9, mc

    # Verify decompiler & disas comment injection from apply=True!
    dec_r, err = tool(5, "defogger_decompile", {"image_id": iid, "symbol": "dispatch_ind", "style": "c"})
    assert not err and "OBSERVED indirect call -> target_add (2x), target_sub (1x)" in dec_r["code"], dec_r
    ann_r, err = tool(6, "defogger_inspect", {"image_id": iid, "kind": "annotations"})
    assert not err and any("OBSERVED *const char" in a["text"] for a in ann_r["annotations"]), ann_r

    # Also test trace_text with JSONL
    mc2, err = tool(7, "defogger_correlate", {"image_id": iid, "trace_text": jsonl_lines, "apply": False})
    assert not err and mc2["total_events"] == 3 and mc2["resolved_indirect"] == 1, mc2

    p.stdin.close()
    assert p.wait(timeout=5) == 0
    print(f"  PASS ({tag}): M5 correlate (KTR v1 columnar+LZ4 + JSONL, CLI & MCP, dynamic edges, hot/cold, OBSERVED types & decompiler comments)")

# ===========================================================================
# TEST SUITE 2: M6 Rewrite (nop, bytes, branch, trampoline, diff, undo/redo, commit)
# ===========================================================================
print("=== 3. M6 Rewrite (MCP & CLI, x86-64 & AArch64, EQUIVALENT/DIVERGENT diff, undo/redo/commit) ===")
for tag in ("x64", "a64"):
    bpath, spath = bins_m56[tag]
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

    op, err = tool(1, "defogger_open", {"path": bpath, "sidecar": spath})
    assert not err
    iid = op["image_id"]

    # Locate instructions inside patch_arith and main_entry
    dis_pa, err = tool(2, "defogger_disas", {"image_id": iid, "symbol": "patch_arith", "count": 10})
    assert not err
    pa_insns = dis_pa["instructions"]
    # Find identity add (add rax, 0 / add x0, x0, #0) and mov 42 (mov eax, 42 / movz x0, #42)
    ident_insn = next(ins for ins in pa_insns if "add" in ins["text"])
    mov42_insn = next(ins for ins in pa_insns if "mov" in ins["text"] and ("0x2a" in ins["text"] or "42" in ins["text"]))

    dis_me, err = tool(3, "defogger_disas", {"image_id": iid, "symbol": "main_entry", "count": 16})
    assert not err
    call_insn = next(ins for ins in dis_me["instructions"] if ins["cf"] == 3)

    # 1) NOP the dead identity add -> SemIR diff MUST be EQUIVALENT!
    pa1, err = tool(10, "defogger_patch_apply", {"image_id": iid, "kind": "nop", "va": ident_insn["va"], "len": ident_insn["len"]})
    assert not err and pa1["ok"] is True and pa1["txn_cnt"] == 1 and pa1["txn_cursor"] == 1, pa1
    df_eq, err = tool(11, "defogger_patch_diff", {"image_id": iid, "symbol": "patch_arith"})
    assert not err and df_eq["status"] == "EQUIVALENT", (tag, df_eq)

    # 2) Patch mov 42 -> mov 77 (bytes) -> SemIR diff MUST be DIVERGENT!
    if tag == "x64":
        new_mov_hex = "b84d000000"  # mov eax, 77
        tramp_hex = "9090"          # nop; nop in code cave
    else:
        new_mov_hex = "a00980d2"    # movz x0, #77 (0xd28009a0 LE)
        tramp_hex = "1f2003d5"      # nop in code cave
    pa2, err = tool(12, "defogger_patch_apply", {"image_id": iid, "kind": "bytes", "va": mov42_insn["va"], "hex": new_mov_hex})
    assert not err and pa2["ok"] is True and pa2["txn_cnt"] == 2 and pa2["txn_cursor"] == 2, pa2
    df_div, err = tool(13, "defogger_patch_diff", {"image_id": iid, "symbol": "patch_arith"})
    assert not err and df_div["status"] == "DIVERGENT", (tag, df_div)

    # 3) Branch patch: redirect call target_add -> target_sub in main_entry
    pa3, err = tool(14, "defogger_patch_apply", {"image_id": iid, "kind": "branch", "va": call_insn["va"], "target": "target_sub", "mode": "call"})
    assert not err and pa3["ok"] is True and pa3["txn_cnt"] == 3, pa3

    # 4) Code-cave trampoline at mov42_insn (5B on x64, 4B on a64)
    pa4, err = tool(15, "defogger_patch_apply", {"image_id": iid, "kind": "trampoline", "va": mov42_insn["va"], "hex": tramp_hex})
    assert not err and pa4["ok"] is True and pa4["txn_cnt"] == 4, pa4

    # Check ledger list
    led, err = tool(16, "defogger_patch_list", {"image_id": iid})
    assert not err and led["txn_cnt"] == 4 and led["txn_cursor"] == 4 and led["txns"][3]["cave_len"] > 0, led

    # Undo trampoline (back to txn_cursor=3: mov 77 is active!), then redo, then undo again
    un1, err = tool(17, "defogger_patch_undo", {"image_id": iid})
    assert not err and un1["txn_cursor"] == 3 and un1["redo_available"] == 1, un1
    re1, err = tool(18, "defogger_patch_redo", {"image_id": iid})
    assert not err and re1["txn_cursor"] == 4 and re1["redo_available"] == 0, re1
    un2, err = tool(19, "defogger_patch_undo", {"image_id": iid})
    assert not err and un2["txn_cursor"] == 3, un2

    # Reject "-" out_path
    send({"jsonrpc": "2.0", "id": 20, "method": "tools/call", "params": {"name": "defogger_patch_commit", "arguments": {"image_id": iid, "out_path": "-"}}})
    assert recv()["error"]["code"] == -32602

    # Commit patched binary!
    patched_path = os.path.join(TMP, f"patched_{tag}")
    cm, err = tool(21, "defogger_patch_commit", {"image_id": iid, "out_path": patched_path})
    assert not err and cm["ok"] is True and cm["applied_txns"] == 3, cm
    os.chmod(patched_path, 0o755)

    # Verify committed binary loads cleanly and if host arch, executes and returns 77!
    insp_p = run_json([WB, "inspect", patched_path])
    assert insp_p["format"] == "ELF64", insp_p
    if (tag == "x64" and HOST_ABI == "sysv_x64") or (tag == "a64" and HOST_ABI == "aapcs64"):
        rc_orig = subprocess.run([bpath]).returncode
        rc_patched = subprocess.run([patched_path]).returncode
        assert rc_orig == 42 and rc_patched == 77, (rc_orig, rc_patched)

    p.stdin.close()
    assert p.wait(timeout=5) == 0

    # Also test CLI `defogger-wb patch ... --out ... --diff ...`
    cli_patched = os.path.join(TMP, f"cli_patched_{tag}")
    cli_df = run_json([WB, "patch", bpath, "nop", ident_insn["va"], str(ident_insn["len"]), "--out", cli_patched, "--diff", "patch_arith", "-g", spath])
    assert cli_df["status"] == "EQUIVALENT" and os.path.isfile(cli_patched), cli_df
    print(f"  PASS ({tag}): M6 rewrite (nop/bytes/branch/trampoline, EQUIVALENT+DIVERGENT diff, undo/redo/commit & live exec verified)")

# ===========================================================================
# TEST SUITE 3: M7 Verified Remediation (Advisor -> Unown -> Sapphire -> Rewrite)
# ===========================================================================
print("=== 4. M7 Verified Remediation (x86-64, AArch64, and Adreno ir3 GPU Shader) ===")
probe_m7_asm = os.path.join(TMP, "probe_m7.asm")
open(probe_m7_asm, "w").write("""import "std/host_exe.asm" as exe

org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=main_m7)

work_rt:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
\t\tframe save abi.lr, locals(s0: u64), align 16
\t\t\t// Intentional PROVEN perf-stack-roundtrip: immediate store -> reload of t0
\t\t\tt0 := a0
\t\t\tmem64[stack + frame.s0] = t0
\t\t\tt0 = mem64[stack + frame.s0]
\t\t\tr0 := t0
\t\t\tr0 += 5
\t\tend
\t\tret
\tend

work_ident:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tr0 := a0
\t\t// Intentional dead 64-bit identity ALU op (with flags killed on x86-64)
\t\tif_arch x86
\t\t\tadd rax, 0
\t\t\tcmp rax, 0
\t\telse
\t\t\tadd x0, x0, #0
\t\tend
\t\tr0 += 2
\t\tret
\tend

main_m7:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tframe save abi.lr, align 16
\t\t\ta0 = 35
\t\t\tinvoke work_rt
\t\t\ta0 := r0
\t\t\tinvoke work_ident
\t\tend
\t\tret
\tend

_text_end:
align exe.PAGE_SIZE
_data_start:
\tqword 0
_data_end:
_mem_end:
emit exe.footer
""")

for abi, tag in (("sysv_x64", "x64"), ("aapcs64", "a64")):
    bpath = os.path.join(TMP, f"probe_m7_{tag}")
    spath = bpath + ".defogger"
    fixed_path = os.path.join(TMP, f"probe_m7_{tag}_fixed")
    subprocess.run([SAP, "build", "--target", abi, "-g", spath, probe_m7_asm, "-o", bpath], check=True)
    os.chmod(bpath, 0o755)

    # Confirm doctor finds perf-stack-roundtrip BEFORE remediation
    doc_before = run_json([WB, "doctor", bpath, "-g", spath])
    rt_before = [f for f in doc_before["findings"] if f["rule"] == "perf-stack-roundtrip"]
    assert len(rt_before) >= 1, (tag, doc_before)

    # Run CLI remediate with Unown + Sapphire + --apply --out
    rem_cli = run_json([WB, "remediate", bpath, "--unown", UNOWN, "--sapphire", SAP, "--apply", "--out", fixed_path, "-g", spath])
    assert rem_cli["total"] >= 2 and rem_cli["proven"] >= 2 and rem_cli["rejected"] == 0, (tag, rem_cli)
    kinds = {pr["kind"] for pr in rem_cli["proposals"] if pr["verdict"] == "PROVEN"}
    assert 1 in kinds and 4 in kinds, (tag, rem_cli)  # 1=ELIM_STACK_RT, 4=DEAD_IDENT_NOP
    assert all(pr["patch_hex"] != "" for pr in rem_cli["proposals"] if pr["verdict"] == "PROVEN"), rem_cli
    os.chmod(fixed_path, 0o755)

    # Re-run doctor on <fixed> -> MUST report 0 perf-stack-roundtrip!
    doc_after = run_json([WB, "doctor", fixed_path, "-g", spath])
    rt_after = [f for f in doc_after["findings"] if f["rule"] == "perf-stack-roundtrip"]
    assert len(rt_after) == 0, (tag, rt_after)

    # Execute host-arch original and fixed binaries -> identical exit code 42!
    if abi == HOST_ABI:
        rc_b = subprocess.run([bpath]).returncode
        rc_a = subprocess.run([fixed_path]).returncode
        assert rc_b == 42 and rc_a == 42, (rc_b, rc_a)

    # Also verify via Resident MCP `defogger_remediate` + `defogger_patch_diff` -> EQUIVALENT!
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

    op, err = tool(1, "defogger_open", {"path": bpath, "sidecar": spath})
    assert not err
    iid = op["image_id"]
    mcp_fixed = os.path.join(TMP, f"probe_m7_{tag}_mcp_fixed")
    rm_mcp, err = tool(2, "defogger_remediate", {
        "image_id": iid,
        "unown_path": UNOWN,
        "sapphire_path": SAP,
        "apply": True,
        "out_path": mcp_fixed,
    })
    assert not err and rm_mcp["proven"] >= 2 and os.path.isfile(mcp_fixed), rm_mcp
    df_rem, err = tool(3, "defogger_patch_diff", {"image_id": iid, "symbol": "work_ident"})
    assert not err and df_rem["status"] == "EQUIVALENT", (tag, df_rem)
    p.stdin.close()
    assert p.wait(timeout=5) == 0
    print(f"  PASS ({tag}): M7 remediate (Unown PROVEN unsat + Sapphire emit + 0 perf-stack-roundtrip after fix + MCP patch_diff EQUIVALENT)")

# Adreno ir3 GPU shader missing (sy) hazard -> Unown PROVEN -> Sapphire emit -> 0 gpu-missing-sy-sync!
def ir3_ldg(dst, base):
    return struct.pack("<Q", (6 << 61) | (3 << 49) | ((dst & 0xff) << 32) | (1 << 24) | (1 << 23) | ((base & 0xff) << 14) | 1)
def ir3_cat2(opc, dst, s0, s1, sy=0, ss=0):
    return struct.pack("<Q", (2 << 61) | ((sy & 1) << 60) | ((opc & 0x3f) << 53) | (1 << 52) | ((ss & 1) << 44) | ((dst & 0xff) << 32) | ((s1 & 0xffff) << 16) | (s0 & 0xffff))
def ir3_end():
    return struct.pack("<Q", 6 << 55)

ir3_bad = os.path.join(TMP, "ir3_m7_bad.bin")
ir3_fixed = os.path.join(TMP, "ir3_m7_fixed.bin")
open(ir3_bad, "wb").write(ir3_ldg(1, 0) + ir3_cat2(0, 2, 1, 3) + ir3_end())

doc_ir3_b = run_json([WB, "doctor", ir3_bad, "--arch", "ir3"])
assert any(f["rule"] == "gpu-missing-sy-sync" for f in doc_ir3_b["findings"]), doc_ir3_b

rem_ir3 = run_json([WB, "remediate", ir3_bad, "--arch", "ir3", "--unown", UNOWN, "--sapphire", SAP, "--apply", "--out", ir3_fixed])
assert rem_ir3["proven"] == 1 and rem_ir3["proposals"][0]["kind"] == 3 and rem_ir3["proposals"][0]["verdict"] == "PROVEN", rem_ir3
assert len(rem_ir3["proposals"][0]["patch_hex"]) == 16, rem_ir3

doc_ir3_a = run_json([WB, "doctor", ir3_fixed, "--arch", "ir3"])
assert not any(f["rule"] == "gpu-missing-sy-sync" for f in doc_ir3_a["findings"]), doc_ir3_a
print("  PASS (ir3): M7 GPU remediate (Unown PROVEN + Sapphire (sy) bit emission -> 0 gpu-missing-sy-sync findings)")
PY

echo "=== ALL MILESTONE 5 / 6 / 7 EVOLUTION E2E TESTS PASSED ==="
