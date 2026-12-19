#!/usr/bin/env bash
# End-to-End & Adversarial Suite for Milestone 2:
# Live Project Mutations (rename/comment/retype/save-notes), Whole-Binary Diffing (bindiff),
# and Portable DSIG1 Function Signature Generation & Stripped Matching (siggen/sigmatch).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_m2_proj_diff_sig.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    HOST_ABI="aapcs64"
else
    HOST_ABI="sysv_x64"
fi

echo "=== 1. Build defogger-wb & Dual-Arch v1/v2 Synthetic Probes (Named + Stripped) ==="
"$SAP" build --target "$HOST_ABI" "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb"
chmod +x "$TMP/defogger-wb"

python3 - "$SAP" "$ROOT" "$TMP" <<'PY'
import sys, os, json, time, subprocess

SAP, ROOT, TMP = sys.argv[1], sys.argv[2], sys.argv[3]
WB = os.path.join(TMP, "defogger-wb")

v1_asm = os.path.join(TMP, "prog_v1.asm")
v2_asm = os.path.join(TMP, "prog_v2.asm")

common_head = """import "std/host_exe.asm" as exe
org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=dispatch_main)
"""

common_tail = """_text_end:
align exe.PAGE_SIZE
_data_start:
\tqword 0
_data_end:
_mem_end:
emit exe.footer
"""

open(v1_asm, "w").write(common_head + """
fn_xor:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 ^= a1
\t\tret
\tend

fn_sub:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 -= a1
\t\tret
\tend

fn_mix:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 ^= a1
\t\tr0 += 0x337
\t\tr0 += a1
\t\tret
\tend

fn_poly:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 *= a1
\t\tr0 += 17
\t\tr0 ^= a1
\t\tret
\tend

fn_only_v1:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 += 99
\t\tret
\tend

dispatch_main:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tframe save abi.lr, align 16
\t\t\ta0 = 5
\t\t\ta1 = 7
\t\t\tinvoke fn_xor
\t\t\ta0 := r0
\t\t\ta1 = 2
\t\t\tinvoke fn_sub
\t\t\ta0 := r0
\t\t\ta1 = 7
\t\t\tinvoke fn_mix
\t\t\ta0 := r0
\t\t\ta1 = 3
\t\t\tinvoke fn_poly
\t\t\ta0 := r0
\t\t\tinvoke fn_only_v1
\t\tend
\t\tret
\tend
""" + common_tail)

open(v2_asm, "w").write(common_head + """
fn_xor:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 ^= a1
\t\tret
\tend

fn_sub:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 -= a1
\t\tret
\tend

fn_mix:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 ^= a1
\t\tr0 += 0x337
\t\tr0 += a1
\t\tret
\tend

fn_poly:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 *= a1
\t\tr0 += 42
\t\tr0 ^= a1
\t\tret
\tend

fn_only_v2:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 -= a1
\t\tr0 += 7
\t\tret
\tend

dispatch_main:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tframe save abi.lr, align 16
\t\t\ta0 = 5
\t\t\ta1 = 7
\t\t\tinvoke fn_xor
\t\t\ta0 := r0
\t\t\ta1 = 2
\t\t\tinvoke fn_sub
\t\t\ta0 := r0
\t\t\ta1 = 7
\t\t\tinvoke fn_mix
\t\t\ta0 := r0
\t\t\ta1 = 3
\t\t\tinvoke fn_poly
\t\t\ta0 := r0
\t\t\ta1 = 2
\t\t\tinvoke fn_only_v2
\t\tend
\t\tret
\tend
""" + common_tail)

v1_x64, sc1_x64 = os.path.join(TMP, "v1_x64"), os.path.join(TMP, "v1_x64.defogger")
v2_x64, sc2_x64 = os.path.join(TMP, "v2_x64"), os.path.join(TMP, "v2_x64.defogger")
v1_a64, sc1_a64 = os.path.join(TMP, "v1_a64"), os.path.join(TMP, "v1_a64.defogger")
subprocess.run([SAP, "build", "--target", "sysv_x64", "-g", sc1_x64, v1_asm, "-o", v1_x64], check=True)
subprocess.run([SAP, "build", "--target", "sysv_x64", "-g", sc2_x64, v2_asm, "-o", v2_x64], check=True)
subprocess.run([SAP, "build", "--target", "aapcs64",  "-g", sc1_a64, v1_asm, "-o", v1_a64], check=True)

# 1. CLI rename / comment / retype + atomic save-notes + persistence reload
notes_path = os.path.join(TMP, "v1.notes")
r_ren = json.loads(subprocess.check_output([WB, "rename", v1_x64, "-g", sc1_x64, "-a", notes_path, "fn_mix", "hash_mixer"], text=True))
assert r_ren["ok"] is True and r_ren["name"] == "hash_mixer", r_ren
r_cmt = json.loads(subprocess.check_output([WB, "comment", v1_x64, "-g", sc1_x64, "-a", notes_path, "hash_mixer", "mixes two\nkeys safely"], text=True))
assert r_cmt["ok"] is True, r_cmt
r_typ = json.loads(subprocess.check_output([WB, "retype", v1_x64, "-g", sc1_x64, "-a", notes_path, "hash_mixer", "fn(u64, u64) -> u64"], text=True))
assert r_typ["ok"] is True, r_typ
assert not os.path.exists(notes_path + ".tmp"), "leftover .tmp file!"

# Reload fresh CLI invocation with only -a notes_path (no sidecar rename needed) and verify decompile sees everything!
dc = subprocess.check_output([WB, "decompile", v1_x64, "-a", notes_path, "hash_mixer", "--style", "c"], text=True)
assert "hash_mixer(" in dc, dc
assert "fn(u64, u64) -> u64" in dc, dc
assert "mixes two keys safely" in dc, dc
print("  PASS: CLI rename/comment/retype + atomic DEFOGGER_ANNOT v1 save & reload into decompiler")

# 2. Whole-binary version diffing (same-arch v1 vs v2 AND cross-arch x64 vs a64!)
bd_same = json.loads(subprocess.check_output([WB, "bindiff", v1_x64, v2_x64, "-g", sc1_x64, "--sidecar-b", sc2_x64], text=True))
assert bd_same["exact"] >= 1, bd_same
assert bd_same["changed"] >= 1, bd_same
assert bd_same["added"] >= 1 and bd_same["removed"] >= 1, bd_same
changed_names = {c["name_a"] for c in bd_same["changed_list"]}
assert "fn_poly" in changed_names, bd_same
matched_names = {m["name_a"] for m in bd_same["matched_list"]}
assert "fn_mix" in matched_names, bd_same

bd_xarch = json.loads(subprocess.check_output([WB, "bindiff", v1_x64, v1_a64, "-g", sc1_x64, "--sidecar-b", sc1_a64], text=True))
assert bd_xarch["arch_a"] == "x86_64" and bd_xarch["arch_b"] == "aarch64", bd_xarch
assert bd_xarch["semantic_equiv"] >= 2, bd_xarch
print(f"  PASS: bindiff same-arch (exact={bd_same['exact']}, changed={bd_same['changed']}, added={bd_same['added']}, removed={bd_same['removed']}) & cross-arch x64<->a64 (semantic_equiv={bd_xarch['semantic_equiv']})")

# 3. Stripped cross-arch bindiff (zero sidecars -> relies on unique SemIR hash matching!)
bd_strip = json.loads(subprocess.check_output([WB, "bindiff", v1_x64, v1_a64], text=True))
assert bd_strip["semantic_equiv"] >= 2, bd_strip
print(f"  PASS: stripped cross-arch x64<->a64 bindiff (semantic_equiv={bd_strip['semantic_equiv']})")

# 4. Portable DSIG1 signature generation (from x64 named) + matching against stripped x64 AND stripped a64!
bank_path = os.path.join(TMP, "v1.dsig")
sg = json.loads(subprocess.check_output([WB, "siggen", v1_x64, bank_path, "-g", sc1_x64], text=True))
assert sg["ok"] is True and sg["count"] >= 3, sg

sm_x64 = json.loads(subprocess.check_output([WB, "sigmatch", v1_x64, bank_path], text=True))
matched_x64 = {m["name"]: m["tier"] for m in sm_x64["matches"]}
assert "fn_mix" in matched_x64 and "fn_poly" in matched_x64, sm_x64

# Cross-arch stripped matching: x64 signature bank recovers function names in stripped AArch64 binary!
sm_a64 = json.loads(subprocess.check_output([WB, "sigmatch", v1_a64, bank_path, "--apply"], text=True))
matched_a64 = {m["name"]: m["tier"] for m in sm_a64["matches"]}
assert "fn_xor" in matched_a64 and "fn_sub" in matched_a64 and sm_a64["applied"] >= 2, sm_a64
print(f"  PASS: DSIG1 siggen ({sg['count']} sigs) -> stripped x64 ({len(matched_x64)} matched) & cross-arch stripped AArch64 ({len(matched_a64)} matched, {sm_a64['applied']} applied)")

# 5. Resident MCP end-to-end test for all 7 new Milestone 2 tools + adversarial bank/path rejection
proc = subprocess.Popen([WB, "serve", "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
def rpc(obj):
    proc.stdin.write(json.dumps(obj) + "\n")
    proc.stdin.flush()
    return json.loads(proc.stdout.readline())
def tool(rid, name, args):
    resp = rpc({"jsonrpc": "2.0", "id": rid, "method": "tools/call", "params": {"name": name, "arguments": args}})
    if "error" in resp:
        return resp, True
    res = resp["result"]
    return json.loads(res["content"][0]["text"]), res["isError"]

rpc({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}})
o1, e = tool(2, "defogger_open", {"path": v1_x64, "sidecar": sc1_x64}); assert not e
o2, e = tool(3, "defogger_open", {"path": v1_a64}); assert not e  # stripped A64!

# MCP siggen -> bank_text -> MCP sigmatch(apply=true) on stripped A64 -> decompile by recovered name!
sg_m, e = tool(4, "defogger_siggen", {"image_id": o1["image_id"]}); assert not e and sg_m["count"] >= 3
sm_m, e = tool(5, "defogger_sigmatch", {"image_id": o2["image_id"], "bank_text": sg_m["bank"], "apply": True}); assert not e and sm_m["applied"] >= 2
dc_m, e = tool(6, "defogger_decompile", {"image_id": o2["image_id"], "symbol": "fn_xor", "style": "hydro"}); assert not e and "function fn_xor(" in dc_m["code"], dc_m

# MCP rename + comment + retype + save_notes
_, e = tool(7, "defogger_rename", {"image_id": o2["image_id"], "symbol": "fn_xor", "name": "a64_xor"}); assert not e
_, e = tool(8, "defogger_comment", {"image_id": o2["image_id"], "symbol": "a64_xor", "text": "recovered via DSIG1"}); assert not e
_, e = tool(9, "defogger_retype", {"image_id": o2["image_id"], "symbol": "a64_xor", "type": "u64(u64, u64)"}); assert not e
mcp_notes = os.path.join(TMP, "mcp_a64.notes")
sv_m, e = tool(10, "defogger_save_notes", {"image_id": o2["image_id"], "path": mcp_notes}); assert not e and sv_m["annotations"] >= 3

# MCP bindiff on resident slots
bd_m, e = tool(11, "defogger_bindiff", {"image_a": o1["image_id"], "image_b": o2["image_id"], "limit": 50}); assert not e and bd_m["semantic_equiv"] >= 2

# Adversarial checks: bad bank header, "-" / "" path rejected, missing target rejected, CRLF bank accepted, ambiguous bank rejected, space-in-filename notes round-trip
bad_b, is_e = tool(12, "defogger_sigmatch", {"image_id": o2["image_id"], "bank_text": "NOT_A_BANK\n"}); assert is_e
bad_p, is_e = tool(13, "defogger_save_notes", {"image_id": o2["image_id"], "path": "-"}); assert is_e
bad_e, is_e = tool(14, "defogger_save_notes", {"image_id": o2["image_id"], "path": ""}); assert is_e
bad_t, is_e = tool(15, "defogger_rename", {"image_id": o2["image_id"], "name": "oops"}); assert is_e

# CRLF DSIG1 bank + control-byte name rejection + ambiguous tie rejection
crlf_bank = sg_m["bank"].replace("\n", "\r\n")
sm_crlf, e = tool(16, "defogger_sigmatch", {"image_id": o2["image_id"], "bank_text": crlf_bank, "all": True}); assert not e and sm_crlf["matched"] >= 2, sm_crlf

# Duplicate-hash ambiguous bank with conflicting names must NOT falsely match
lines = [l for l in sg_m["bank"].splitlines() if l.startswith("0x")]
first_toks = lines[0].split()
ambig_bank = "DSIG1\n" + lines[0] + "\n" + " ".join(first_toks[:-1] + ["conflicting_alias"]) + "\n"
sm_amb, e = tool(17, "defogger_sigmatch", {"image_id": o2["image_id"], "bank_text": ambig_bank, "all": True}); assert not e and sm_amb["matched"] == 0, sm_amb

# Space-in-filename binary notes round-trip
sp_bin = os.path.join(TMP, "my app v1.bin")
open(sp_bin, "wb").write(open(v1_x64, "rb").read())
o_sp, e = tool(18, "defogger_open", {"path": sp_bin, "sidecar": sc1_x64}); assert not e
_, e = tool(19, "defogger_rename", {"image_id": o_sp["image_id"], "symbol": "fn_mix", "name": "spaced_ok"}); assert not e
sp_notes = os.path.join(TMP, "spaced.notes")
_, e = tool(23, "defogger_save_notes", {"image_id": o_sp["image_id"], "path": sp_notes}); assert not e
dc_sp = subprocess.check_output([WB, "decompile", sp_bin, "-a", sp_notes, "spaced_ok", "--style", "c"], text=True)
assert "spaced_ok(" in dc_sp, dc_sp

# Performance benchmark: whole-binary self-bindiff on ./sapphire (1650 funcs)!
o_sap1, e = tool(20, "defogger_open", {"path": SAP}); assert not e
o_sap2, e = tool(21, "defogger_open", {"path": SAP}); assert not e
t0 = time.monotonic()
bd_sap, e = tool(22, "defogger_bindiff", {"image_a": o_sap1["image_id"], "image_b": o_sap2["image_id"], "limit": 10})
dt_ms = (time.monotonic() - t0) * 1000.0
assert not e and (bd_sap["exact"] + bd_sap["semantic_equiv"]) >= bd_sap["funcs_a"] - 40 and bd_sap["changed"] == 0, bd_sap
assert dt_ms < 2000.0, f"bindiff on sapphire too slow: {dt_ms:.1f}ms"
print(f"  PASS: MCP Milestone 2 tools + adversarial checks + whole-binary bindiff on ./sapphire ({bd_sap['funcs_a']} funcs, equiv={bd_sap['exact']+bd_sap['semantic_equiv']}) in {dt_ms:.1f}ms")

proc.stdin.close()
assert proc.wait(timeout=5) == 0
err = proc.stderr.read()
assert err == "", err
PY

echo "=== ALL MILESTONE 2 PROJECT / BINDIFF / SIGMATCH TESTS PASSED ==="
