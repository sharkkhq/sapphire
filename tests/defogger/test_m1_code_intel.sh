#!/usr/bin/env bash
# tests/defogger/test_m1_code_intel.sh — Milestone 1 Code Intelligence & Structural Decompiler Regression Suite
# Covers:
#   1. Structured decompile (C & Hydro): while, do-while, if/else diamond, if/else inside loop
#      (verifying back-edge goto is NOT dropped), stack locals var_*, string preview,
#      ANNOT_CMT & ANNOT_TYPE, inferred arity, negative immediates, unary ops (NEG/NOT).
#   2. Indexed xrefs correctness + <1ms/query latency on ./sapphire.
#   3. Callgraph: callers, callees, depth 1/2, recursive detection, large callgraph speed.
#   4. Backward data-flow slice: dependency chain, CALL seed, invalid VA & invalid reg handling.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
WB="${WB:-$ROOT/defogger-wb}"
TMP="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_m1_code_intel.XXXXXX")"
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

echo "=== 1. Build Synthetic x86-64 & AArch64 ELF64 Code-Intel Probe Binaries ==="
cat > "$TMP/m1_probe.asm" <<'EOF'
import "std/host_exe.asm" as exe

org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=fn_entry)

align 16
fn_callee2:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		r0 := a0
		r0 += a1
		ret
	end

align 16
fn_mid:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke fn_callee2
		end
		ret
	end

align 16
fn_rec:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			if a0 == 0 then
				a1 = 42
				invoke fn_mid
				goto .done
			end
			a0 -= 1
			invoke fn_rec
		.done:
		end
		ret
	end

align 16
fn_while:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = 0
	.hdr:
		if a0 == 0 then
			goto .exit
		end
		r0 += a0
		a0 -= 1
		goto .hdr
	.exit:
		ret
	end

align 16
fn_dowhile:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = 0
	.lp:
		r0 += 1
		a0 -= 1
		if a0 ~= 0 then
			goto .lp
		end
		ret
	end

align 16
fn_diamond:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		if a0 ~= 0 then
			goto .tarm
		end
		r0 = 10
		goto .merge
	.tarm:
		r0 = 20
	.merge:
		r0 += 1
		ret
	end

align 16
fn_loop_ifelse:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 = 0
	.lhdr:
		if a0 == 0 then
			goto .lexit
		end
		if a0 <u 5 then
			goto .lsmall
		end
		r0 += 2
		a0 -= 1
		goto .lhdr
	.lsmall:
		r0 += 1
		a0 -= 1
		goto .lhdr
	.lexit:
		ret
	end

align 16
fn_stack_str:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(s0: u64, s1: u64), align 16
			mem64[stack + frame.s0] = a0
			mem64[stack + frame.s1] = a1
			addr.near @t0, msg_hello
			a0 = mem64[stack + frame.s0]
			a1 = mem64[stack + frame.s1]
			invoke fn_callee2
			r0 += t0
		end
		ret
	end

align 16
fn_neg_unary:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		r0 := a0
		if_arch x86
			neg rax
		else
			neg x0, x0
		end
		t0 := a0
		t0 = ~t0
		r0 += t0
		if_arch x86
			add rax, -8
		else
			sub x0, x0, #8
		end
		ret
	end

align 16
fn_slice_chain:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		t0 := a0
		t0 += 7
		t1 := a1
		t1 += 3
		r0 := t0
		r0 += t1
		ret
	end

align 16
fn_entry:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 3
			a1 = 4
			invoke fn_rec
			a0 = 5
			invoke fn_while
			a0 = 5
			invoke fn_dowhile
			a0 = 1
			invoke fn_diamond
			a0 = 7
			invoke fn_loop_ifelse
			a0 = 2
			a1 = 3
			invoke fn_stack_str
			a0 = 9
			invoke fn_neg_unary
			a0 = 11
			a1 = 22
			invoke fn_slice_chain
		end
		ret
	end

_text_end:
align exe.PAGE_SIZE
_data_start:
msg_hello:
	byte "hello_m1_intel", 0
_data_end:
_mem_end:
emit exe.footer
EOF

"$SAP" build --target sysv_x64 -g "$TMP/probe_x64.defogger" "$TMP/m1_probe.asm" -o "$TMP/probe_x64"
"$SAP" build --target aapcs64  -g "$TMP/probe_a64.defogger" "$TMP/m1_probe.asm" -o "$TMP/probe_a64"
echo "  PASS: built x86-64 & AArch64 ELF64 probes with .defogger sidecars"

echo "=== 2. Structured Decompiler, Indexed Xrefs, Callgraph & Slice Verification ==="
python3 - "$WB" "$SAP" "$TMP" <<'PY'
import json, os, subprocess, sys, time

WB, SAP, TMP = sys.argv[1], sys.argv[2], sys.argv[3]

def run_wb(*args):
    return subprocess.check_output([WB, *args], text=True)

for arch, bin_path in [("x86-64", os.path.join(TMP, "probe_x64")), ("AArch64", os.path.join(TMP, "probe_a64"))]:
    sc_path = bin_path + ".defogger"
    funcs_j = json.loads(run_wb("funcs", "-g", sc_path, bin_path))
    fmap = {f["name"]: int(f["va"], 16) for f in funcs_j["functions"]}

    # Create notes file exercising ANNOT_TYPE (on fn_callee2 entry) and ANNOT_CMT (on live insn)
    dis_c2 = json.loads(run_wb("disas", "-g", sc_path, bin_path, "fn_callee2", "--limit", "10"))
    ins_list = dis_c2.get("instructions") or dis_c2.get("insns") or []
    live_va = int(ins_list[1]["va"], 16) if len(ins_list) > 1 else fmap["fn_callee2"]
    notes_path = bin_path + ".defogger.notes"
    c2_va = fmap["fn_callee2"]
    with open(notes_path, "w") as nf:
        nf.write(f"TYPE 0 {hex(c2_va)} - u64 fn_callee2(u64 x, u64 y)\n")
        nf.write(f"CMT 0 {hex(live_va)} - sum_two_args_cmt\n")

    # ---- A. Structured Decompiler (C & Hydro) ----
    # 1. Header-tested while loop
    dc_while_c = run_wb("decompile", "-g", sc_path, bin_path, "fn_while")
    dc_while_h = run_wb("decompile", "-g", sc_path, "--style", "hydro", bin_path, "fn_while")
    assert "while (" in dc_while_c, f"{arch} fn_while C missing while:\n{dc_while_c}"
    assert "while " in dc_while_h and " do" in dc_while_h, f"{arch} fn_while Hydro missing while..do:\n{dc_while_h}"

    # 2. Single-block do-while self-loop
    dc_dw_c = run_wb("decompile", "-g", sc_path, bin_path, "fn_dowhile")
    dc_dw_h = run_wb("decompile", "-g", sc_path, "--style", "hydro", bin_path, "fn_dowhile")
    assert "do {" in dc_dw_c and "} while (" in dc_dw_c, f"{arch} fn_dowhile C missing do..while:\n{dc_dw_c}"
    assert "while true do" in dc_dw_h and "break" in dc_dw_h, f"{arch} fn_dowhile Hydro missing while true..break:\n{dc_dw_h}"

    # 3. Structured if/else diamond
    dc_dia_c = run_wb("decompile", "-g", sc_path, bin_path, "fn_diamond")
    dc_dia_h = run_wb("decompile", "-g", sc_path, "--style", "hydro", bin_path, "fn_diamond")
    assert "if (" in dc_dia_c and "} else {" in dc_dia_c, f"{arch} fn_diamond C missing if/else:\n{dc_dia_c}"
    assert "if " in dc_dia_h and "then" in dc_dia_h and "else" in dc_dia_h, f"{arch} fn_diamond Hydro missing if/else:\n{dc_dia_h}"

    # 4. Adversarial: if/else inside loop — back-edge goto MUST NOT be dropped!
    dc_lif_c = run_wb("decompile", "-g", sc_path, bin_path, "fn_loop_ifelse")
    assert "goto bb_1;" in dc_lif_c, f"{arch} fn_loop_ifelse DROPPED back-edge goto bb_1:\n{dc_lif_c}"

    # 5. Stack locals var_*, string preview, inferred call arity
    dc_ss_c = run_wb("decompile", "-g", sc_path, bin_path, "fn_stack_str")
    assert "var_" in dc_ss_c, f"{arch} fn_stack_str missing stack local var_*:\n{dc_ss_c}"
    assert "hello_m1_intel" in dc_ss_c, f"{arch} fn_stack_str missing string preview:\n{dc_ss_c}"
    assert "fn_callee2(arg0, arg1)" in dc_ss_c, f"{arch} fn_stack_str missing inferred 2-arg call:\n{dc_ss_c}"

    # 6. ANNOT_TYPE & ANNOT_CMT rendering
    dc_c2_c = run_wb("decompile", "-g", sc_path, bin_path, "fn_callee2")
    assert "// type: u64 fn_callee2(u64 x, u64 y)" in dc_c2_c, f"{arch} missing ANNOT_TYPE:\n{dc_c2_c}"
    assert "sum_two_args_cmt" in dc_c2_c, f"{arch} missing ANNOT_CMT:\n{dc_c2_c}"

    # 7. Negative immediates & unary ops (NEG/NOT) — no `+ 0xfffffffffffffff8`, no `op 0x0` in live body
    dc_nu_c = run_wb("decompile", "-g", sc_path, bin_path, "fn_neg_unary")
    nu_body = dc_nu_c.split("return")[0]
    assert "0xfffffffffffffff8" not in nu_body, f"{arch} fn_neg_unary has raw unsigned -8:\n{dc_nu_c}"
    assert " op 0x0" not in nu_body, f"{arch} fn_neg_unary has ugly unary 'op 0x0':\n{dc_nu_c}"
    assert "- 0x8" in nu_body or "-0x8" in nu_body, f"{arch} fn_neg_unary missing clean -8:\n{dc_nu_c}"
    assert "= -" in nu_body, f"{arch} fn_neg_unary missing unary NEG (= -):\n{dc_nu_c}"
    assert "~" in nu_body, f"{arch} fn_neg_unary missing unary NOT (~):\n{dc_nu_c}"

    # ---- B. Callgraph (callers, callees, depth 1/2, recursive) ----
    cg_d1 = json.loads(run_wb("callgraph", "-g", sc_path, "--depth", "1", bin_path, "fn_rec"))
    assert cg_d1["is_recursive"] is True and cg_d1["is_leaf"] is False, cg_d1
    assert any(c["name"] == "fn_entry" for c in cg_d1["callers"]), cg_d1
    assert any(c["name"] == "fn_mid" and c["depth"] == 1 for c in cg_d1["callees"]), cg_d1
    assert not any(c["name"] == "fn_callee2" for c in cg_d1["callees"]), cg_d1

    cg_d2 = json.loads(run_wb("callgraph", "-g", sc_path, "--depth", "2", bin_path, "fn_rec"))
    assert any(c["name"] == "fn_callee2" and c["depth"] == 2 for c in cg_d2["callees"]), cg_d2

    # ---- C. Backward Data-Flow Slice ----
    sl_j = json.loads(run_wb("slice", "-g", sc_path, bin_path, "fn_slice_chain"))
    assert len(sl_j["steps"]) >= 3, f"{arch} slice too short: {sl_j}"
    assert sl_j["steps"][-1]["op"] == "ret", sl_j

    # Invalid VA outside function -> empty steps (no crash, no bogus match)
    sl_bad_va = json.loads(run_wb("slice", "-g", sc_path, bin_path, "fn_slice_chain", "0xdeadbeef"))
    assert sl_bad_va["steps"] == [], f"{arch} out-of-range VA should return empty steps: {sl_bad_va}"

    # Invalid reg on CLI -> non-zero exit code
    r_bad = subprocess.run([WB, "slice", "-g", sc_path, bin_path, "fn_slice_chain", "bogus_reg_xyz"], capture_output=True, text=True)
    assert r_bad.returncode != 0, f"{arch} invalid reg should fail on CLI"

    print(f"  PASS ({arch}): decompile (while/do-while/diamond/loop-if-else/locals/str/annot/arity/neg/unary), callgraph (depth 1+2, recursive), slice")

# ---- D. Resident MCP Server: Indexed Xref Latency (<1ms/query), Large Callgraph Speed & Invalid Slice Reg ----
proc = subprocess.Popen([WB, "serve", "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
def rpc(rid, method, params=None):
    req = {"jsonrpc": "2.0", "id": rid, "method": method}
    if params is not None:
        req["params"] = params
    proc.stdin.write(json.dumps(req) + "\n")
    proc.stdin.flush()
    line = proc.stdout.readline()
    assert line, f"EOF on RPC {rid}"
    return json.loads(line)

def call_tool(rid, name, args):
    resp = rpc(rid, "tools/call", {"name": name, "arguments": args})
    txt = resp["result"]["content"][0]["text"]
    return json.loads(txt), resp["result"].get("isError", False)

open_res, is_err = call_tool(1, "defogger_open", {"path": SAP})
assert not is_err and "image_id" in open_res, open_res
img_id = open_res["image_id"]

# Collect 50 real function VAs from ./sapphire for indexed xref latency benchmark
fn_res, _ = call_tool(2, "defogger_inspect", {"image_id": img_id, "kind": "functions", "limit": 50})
vas = [f["va"] for f in fn_res["functions"] if f.get("va")]
assert len(vas) >= 20, len(vas)

t0 = time.monotonic()
total_xrefs = 0
for idx, va in enumerate(vas):
    xr, xerr = call_tool(10 + idx, "defogger_xrefs", {"image_id": img_id, "va": va, "dir": "both", "limit": 50})
    assert not xerr and "xrefs" in xr, xr
    total_xrefs += len(xr["xrefs"])
dt_ms = (time.monotonic() - t0) * 1000.0
per_q = dt_ms / len(vas)
assert per_q < 1.0, f"Indexed xrefs too slow: {per_q:.3f}ms/query ({dt_ms:.1f}ms for {len(vas)} queries)"
assert total_xrefs > 0, "Expected >0 xrefs across sapphire functions"

# Large callgraph speed test on ./sapphire (depth=4 from entry/first non-leaf function)
t1 = time.monotonic()
cg_big, cg_err = call_tool(100, "defogger_callgraph", {"image_id": img_id, "va": vas[0], "depth": 4})
cg_ms = (time.monotonic() - t1) * 1000.0
assert not cg_err and "callees" in cg_big, cg_big
assert cg_ms < 250.0, f"Large callgraph too slow (possible quadratic regression): {cg_ms:.1f}ms"

# MCP slice invalid reg handling
sl_err_j, sl_is_err = call_tool(101, "defogger_slice", {"image_id": img_id, "va": vas[0], "reg": "not_a_reg"})
assert sl_is_err and sl_err_j.get("ok") is False, (sl_err_j, sl_is_err)

proc.stdin.close()
rc = proc.wait(timeout=5)
err_out = proc.stderr.read()
assert rc == 0 and err_out == "", (rc, err_out)
print(f"  PASS (MCP on ./sapphire): {len(vas)} indexed xref queries in {dt_ms:.1f}ms ({per_q:.3f}ms/query, {total_xrefs} xrefs), depth-4 callgraph in {cg_ms:.1f}ms, invalid reg rejected")
PY

echo "=== ALL MILESTONE 1 CODE-INTEL & DECOMPILER TESTS PASSED ==="
