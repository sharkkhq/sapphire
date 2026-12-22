#!/usr/bin/env bash
# End-to-End & Adversarial Suite for `defogger-wb`
# Portable Native Binary Inspector, 5-ISA Disassembler, CFG/Xref/Decompiler,
# Shared Semantic IR Cross-Arch Equivalence, Evidence-Backed Doctor & Resident MCP Server.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_defogger_wb.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    HOST_ABI="aapcs64"
else
    HOST_ABI="sysv_x64"
fi

echo "=== 1. 6-ABI Shared Semantic IR & Dual-Arch Workbench Contract Proofs ==="
"$SAP" check --target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
    --check-unemitted --std-pin --pin-safe --lint --fmt "$ROOT/std/ir/semir.asm" >/dev/null
"$SAP" check --target aapcs64,sysv_x64 --check-unemitted --std-pin --pin-safe "$ROOT/tools/defogger/wb/session.asm" >/dev/null
echo "  PASS: std/ir/semir.asm (6-ABI) & tools/defogger/wb/* (aapcs64+sysv_x64) 100% PROVEN, 0 findings"

echo "=== 2. Build Portable Freestanding defogger-wb (aapcs64, sysv_x64, darwin_a64) ==="
"$SAP" build --target "$HOST_ABI" "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb"
chmod +x "$TMP/defogger-wb"
"$SAP" build --target sysv_x64 "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb_x64"
"$SAP" build --target darwin_a64 "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb_darwin"
echo "  PASS: built host($HOST_ABI), sysv_x64, darwin_a64 binaries ($(wc -c < "$TMP/defogger-wb")B native)"

echo "=== 3. Live Multi-Format Inspection, Cross-Arch Equiv, Evidence-Backed Doctor & Resident MCP Torture ==="
python3 - "$SAP" "$ROOT" "$TMP" <<'PY'
import sys, os, json, time, struct, subprocess

SAP, ROOT, TMP = sys.argv[1], sys.argv[2], sys.argv[3]
WB = os.path.join(TMP, "defogger-wb")

# ---- A. Real multi-format binary inspection (ELF64 A64, ELF64 x64, Mach-O 64, SPIR-V) ----
j_sap = json.loads(subprocess.check_output([WB, "inspect", SAP], text=True))
assert j_sap["format"] == "ELF64" and j_sap["functions"] >= 500 and j_sap["instructions"] >= 100000 and j_sap["xrefs"] >= 20000, j_sap
assert j_sap["analysis_us"] < 500000, f"Too slow: {j_sap['analysis_us']}us"

j_x64 = json.loads(subprocess.check_output([WB, "inspect", os.path.join(TMP, "defogger-wb_x64")], text=True))
assert j_x64["format"] == "ELF64" and j_x64["arch"] == "x86_64" and j_x64["functions"] >= 50 and j_x64["xrefs"] >= 100, j_x64

j_mac = json.loads(subprocess.check_output([WB, "inspect", os.path.join(TMP, "defogger-wb_darwin")], text=True))
assert j_mac["format"] == "Mach-O64" and j_mac["arch"] == "aarch64" and j_mac["sections"] >= 1 and j_mac["instructions"] >= 1000, j_mac

# Minimal SPIR-V 1.0 module (header + OpCapability + OpMemoryModel + OpFunction + OpIAdd + OpReturn + OpFunctionEnd)
spv_path = os.path.join(TMP, "sample.spv")
spv_words = [
    0x07230203, 0x00010000, 0, 16, 0,
    (2 << 16) | 17, 1,           # OpCapability Shader
    (3 << 16) | 14, 0, 1,        # OpMemoryModel Logical GLSL450
    (5 << 16) | 54, 1, 2, 0, 3,  # OpFunction
    (5 << 16) | 128, 1, 4, 5, 6, # OpIAdd
    (1 << 16) | 253,             # OpReturn
    (1 << 16) | 56,              # OpFunctionEnd
]
open(spv_path, "wb").write(struct.pack(f"<{len(spv_words)}I", *spv_words))
j_spv = json.loads(subprocess.check_output([WB, "inspect", spv_path], text=True))
assert j_spv["format"] == "SPIR-V" and j_spv["arch"] == "spirv" and j_spv["instructions"] == 7, j_spv
print(f"  PASS: multi-format inspect (ELF64 A64 {j_sap['analysis_us']/1000:.1f}ms / {j_sap['functions']} funcs / {j_sap['xrefs']} xrefs, ELF64 x64, Mach-O64, SPIR-V)")

# ---- B. Build real cross-arch (aapcs64 + sysv_x64) pair with .defogger sidecars + ABI clobber test ----
pair_asm = os.path.join(TMP, "pair.asm")
open(pair_asm, "w").write("""import "std/host_exe.asm" as exe
org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=add_pair)
contract add_pair
\tinputs abi.arg0, abi.arg1
\toutputs abi.ret0
\tclobbers abi.ret0, flags
\tstack_max 0
\tstack_net 0
end
add_pair:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 += a1
\t\tret
\tend
contract sub_pair
\tinputs abi.arg0, abi.arg1
\toutputs abi.ret0
\tclobbers abi.ret0, flags
\tstack_max 0
\tstack_net 0
end
sub_pair:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
\t\tr0 := a0
\t\tr0 -= a1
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
pair_a64, sc_a64 = os.path.join(TMP, "pair_a64"), os.path.join(TMP, "pair_a64.defogger")
pair_x64, sc_x64 = os.path.join(TMP, "pair_x64"), os.path.join(TMP, "pair_x64.defogger")
subprocess.run([SAP, "build", "--target", "aapcs64", "-g", sc_a64, pair_asm, "-o", pair_a64], check=True)
subprocess.run([SAP, "build", "--target", "sysv_x64", "-g", sc_x64, pair_asm, "-o", pair_x64], check=True)

# ---- B2. Regression #216: sidecar local sub-labels (.L*, .ret) are not function boundaries ----
labels_asm = os.path.join(TMP, "labels.asm")
open(labels_asm, "w").write("""import "std/host_exe.asm" as exe
org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=good_ret)
good_ret:
\tdo
\t\tlet a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, sv @ abi.s0
\t\tframe save abi.lr, abi.s0, align 16
\t\t\tif a0 == 0 then
\t\t\t\tr0 = a1
\t\t\t\tgoto .ret
\t\t\tend
\t\t\tsv = a0
\t\t\tsv += a1
\t\t\tr0 = sv
\t\t.ret:
\t\tend
\t\tret
\tend
good_L:
\tdo
\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, sv @ abi.s1
\t\tframe save abi.lr, abi.s1, align 16
\t\t\tsv = a0
\t\t\tsv += 7
\t\t\tr0 = sv
\t\t.Lepilogue:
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
    l_bin = os.path.join(TMP, f"labels_{tag}")
    l_sc = l_bin + ".defogger"
    subprocess.run([SAP, "build", "--target", abi, "-g", l_sc, labels_asm, "-o", l_bin], check=True)
    syms = json.loads(subprocess.check_output([WB, "inspect", l_bin, "symbols", "-g", l_sc], text=True))
    by_name = {}
    for s in syms["symbols"]:
        by_name.setdefault(s["name"], s)
    assert by_name["good_ret"]["kind"] == 1 and by_name["good_L"]["kind"] == 1, by_name
    for local in (".ret", ".Lepilogue", ".L84", ".entry_ptr"):
        if local in by_name:
            assert by_name[local]["kind"] != 1, (tag, local, by_name[local])
    # Local sub-labels remain intact for disassembly/VA resolution
    ret_va = by_name[".ret"]["va"]
    dis = json.loads(subprocess.check_output([WB, "disas", l_bin, ".ret", "-g", l_sc], text=True))
    assert dis["va"] == ret_va and len(dis["instructions"]) >= 1, dis
    fns = json.loads(subprocess.check_output([WB, "funcs", l_bin, "-g", l_sc], text=True))
    fnames = {f["name"] for f in fns["functions"]}
    assert fnames == {"_start", "good_ret", "good_L"}, (tag, fnames)
    # Doctor must not seed sub-labels as functions => 0 false-positive ABI clobber findings
    doc_l = json.loads(subprocess.check_output([WB, "doctor", l_bin, "-g", l_sc], text=True))
    clob = [f for f in doc_l["findings"] if f["rule"] == "abi-callee-saved-clobber"]
    assert clob == [], (tag, doc_l)
print("  PASS: sidecar local sub-labels (.L*, .ret) preserved for disas/VA lookup but not seeded as SYM_FUNC (0 false ABI clobber findings on x64+a64)")

# Raw AArch64 ABI callee-saved clobber fixture: bad_clob writes x19 without saving it, then ret!
bad_abi = os.path.join(TMP, "bad_abi_a64.bin")
# add x19, x0, x1 (0x8b010013); mov x0, x19 (0xaa1303e0); ret (0xd65f03c0)
open(bad_abi, "wb").write(struct.pack("<3I", 0x8b010013, 0xaa1303e0, 0xd65f03c0))
doc_abi = json.loads(subprocess.check_output([WB, "doctor", bad_abi, "--arch", "a64", "--org", "0x401000"], text=True))
# Note: entry_va == 0x401000 is skipped as _start; put a 1-insn trampoline before it or inspect with org=0x400000 + call!
# Better: trampoline bl 0x401008; ret; bad_clob: add x19, x0, x1; ret
open(bad_abi, "wb").write(struct.pack("<4I", 0x94000002, 0xd65f03c0, 0x8b010013, 0xd65f03c0))
doc_abi = json.loads(subprocess.check_output([WB, "doctor", bad_abi, "--arch", "a64", "--org", "0x401000"], text=True))
assert doc_abi["proven"] == 1 and doc_abi["findings"][0]["rule"] == "abi-callee-saved-clobber", doc_abi
assert doc_abi["findings"][0]["tier"] == "PROVEN" and len(doc_abi["findings"][0]["slice"]) >= 1, doc_abi

# Regression (#244): AArch64 single-reg pre-index `str x19, [sp, -16]!` (0xf81f0ff3) & post-index
# `ldr x19, [sp], 16` (0xf84107f3) must decode cleanly (not `unk`) and produce 0 false ABI clobbers!
preidx_abi = os.path.join(TMP, "preidx_abi_a64.bin")
open(preidx_abi, "wb").write(struct.pack("<6I",
    0x94000002, # bl 0x401008
    0xd65f03c0, # ret
    0xf81f0ff3, # str x19, [sp, -16]!
    0x8b010013, # add x19, x0, x1
    0xf84107f3, # ldr x19, [sp], 16
    0xd65f03c0, # ret
))
dis_pre = json.loads(subprocess.check_output([WB, "disas", preidx_abi, "0x401008", "4", "--arch", "a64", "--org", "0x401000"], text=True))
assert dis_pre["instructions"][0]["text"].startswith("str "), dis_pre
assert dis_pre["instructions"][2]["text"].startswith("ldr "), dis_pre
doc_pre = json.loads(subprocess.check_output([WB, "doctor", preidx_abi, "--arch", "a64", "--org", "0x401000"], text=True))
clob_pre = [f for f in doc_pre["findings"] if f["rule"] == "abi-callee-saved-clobber"]
assert clob_pre == [], doc_pre
print("  PASS: #244 AArch64 pre/post-index str/ldr (0xf81f0ff3 / 0xf84107f3) decode cleanly with 0 false ABI clobbers")

# Regression (#242): PF_X single-segment ELF64 with DFGR sidecar must NOT classify Hydro `_L47`,
# `*__jt_*` jump tables, `_hstr_*`, `_table`, or odd-aligned `.rodata` labels as SYM_FUNC!
r242_asm = os.path.join(TMP, "r242.asm")
open(r242_asm, "w").write('''
import "std/host_exe.asm" as hex
import "std/abi/linux.asm" as lsys

org hex.ORG_BASE
emit hex.header_wx(entry=_start, text_end=text_end, mem_end=text_end)

contract work_242
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

region text, align=16
work_242:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, sv @ abi.s0
		frame save abi.lr, abi.s0, align 16
			sv := a0
			if sv == 0 then
				goto _L47
			end
			sv += 1
			_L47:
			r0 := sv
		end
		ret
	end
align 4
work_242__jt_0:
	dword _L47 - work_242__jt_0

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 7
			invoke work_242
			a0 := r0
			sys_trap lsys.SYS_EXIT
		end
	end
end

region rodata, align=16
_table:
	byte 1, 2, 3, 4, 5
_hstr_617:
	byte "hello", 0
_hstr_668:
	byte "odd_va_str", 0
end

emit text
emit rodata
text_end:
''')
for abi, tag in (("aapcs64", "a64"), ("sysv_x64", "x64")):
    b242 = os.path.join(TMP, f"r242_{tag}")
    s242 = b242 + ".defogger"
    subprocess.run([SAP, "build", "--target", abi, "-g", s242, r242_asm, "-o", b242], check=True)
    fns242 = json.loads(subprocess.check_output([WB, "funcs", b242, "-g", s242], text=True))
    fnames242 = {f["name"] for f in fns242["functions"]}
    assert "work_242" in fnames242 and "_start" in fnames242, (tag, fnames242)
    for bad_fn in ("_L47", "work_242__jt_0", "_table", "_hstr_617", "_hstr_668", "text_end"):
        assert bad_fn not in fnames242, (tag, bad_fn, fnames242)
    doc242 = json.loads(subprocess.check_output([WB, "doctor", b242, "-g", s242], text=True))
    clob242 = [f for f in doc242["findings"] if f["rule"] == "abi-callee-saved-clobber"]
    assert clob242 == [], (tag, doc242)
print("  PASS: #242 DFGR sidecar excludes _L*, *__jt_*, _table, _hstr_* & odd-VA rodata from SYM_FUNC (0 false ABI clobbers on x64+a64)")

# ---- C. Static GPU Hazard Prover (Adreno A7xx ir3 + AMD RDNA2) ----
# Real Adreno A7xx ir3 encodings (verified against std/gpu/adreno/ir3.asm & Mesa ir3-cat{0,2,4,6}.xml):
#   Cat6 ldg.u32 r1, g[r0+0] -> Cat2 add.f r2, r1, r3 (NO (sy)!) -> Cat4 rcp r4, r2 -> Cat2 add.f r5, r4, r3 (NO (ss)!) -> Cat0 end
ir3_bad = os.path.join(TMP, "ir3_bad.bin")
def ir3_ldg(dst, base):
    return struct.pack("<Q", (6 << 61) | (3 << 49) | ((dst & 0xff) << 32) | (1 << 24) | (1 << 23) | ((base & 0xff) << 14) | 1)
def ir3_cat2(opc, dst, s0, s1, sy=0, ss=0):
    return struct.pack("<Q", (2 << 61) | ((sy & 1) << 60) | ((opc & 0x3f) << 53) | (1 << 52) | ((ss & 1) << 44) | ((dst & 0xff) << 32) | ((s1 & 0xffff) << 16) | (s0 & 0xffff))
def ir3_cat4(opc, dst, s0, sy=0, ss=0):
    return struct.pack("<Q", (4 << 61) | ((sy & 1) << 60) | ((opc & 0x3f) << 53) | (1 << 52) | ((ss & 1) << 44) | ((dst & 0xff) << 32) | (s0 & 0xffff))
def ir3_end():
    return struct.pack("<Q", 6 << 55)
open(ir3_bad, "wb").write(
    ir3_ldg(1, 0) +                  # ldg.u32 r1, g[r0+0] (needs sy)
    ir3_cat2(0, 2, 1, 3) +           # add.f r2, r1, r3 (MISSING sy!)
    ir3_cat4(0, 4, 2) +              # rcp r4, r2 (needs ss)
    ir3_cat2(0, 5, 4, 3) +           # add.f r5, r4, r3 (MISSING ss!)
    ir3_end()                        # end
)
doc_ir3_bad = json.loads(subprocess.check_output([WB, "doctor", ir3_bad, "--arch", "ir3"], text=True))
rules = [f["rule"] for f in doc_ir3_bad["findings"]]
assert doc_ir3_bad["proven"] == 2 and "gpu-missing-sy-sync" in rules and "gpu-missing-ss-sync" in rules, doc_ir3_bad
assert all(f["tier"] == "PROVEN" and len(f["slice"]) == 2 for f in doc_ir3_bad["findings"]), doc_ir3_bad

ir3_ok = os.path.join(TMP, "ir3_ok.bin")
open(ir3_ok, "wb").write(
    ir3_ldg(1, 0) +
    ir3_cat2(0, 2, 1, 3, sy=1) +     # (sy) present (bit 60)!
    ir3_cat4(0, 4, 2) +
    ir3_cat2(0, 5, 4, 3, ss=1) +     # (ss) present (bit 44)!
    ir3_end()
)
doc_ir3_ok = json.loads(subprocess.check_output([WB, "doctor", ir3_ok, "--arch", "ir3"], text=True))
assert doc_ir3_ok["proven"] == 0, doc_ir3_ok

# AMD RDNA2: global_load v1, [v0] (hi6=0x37) -> v_add v2, v1, v3 (NO s_waitcnt!) -> s_endpgm
rdna_bad = os.path.join(TMP, "rdna_bad.bin")
gl_lo = (0x37 << 26) | (12 << 18)       # global_load
gl_hi = (1 << 24) | 0                   # vdst=1, vaddr=0
vadd  = (2 << 17) | (3 << 9) | 1        # vop2 vdst=2, src0=1, vsrc1=3
endpgm = (0x17f << 23) | (1 << 16)
wait0  = (0x17f << 23) | (12 << 16) | 0 # s_waitcnt vmcnt(0) lgkmcnt(0)
open(rdna_bad, "wb").write(struct.pack("<4I", gl_lo, gl_hi, vadd, endpgm))
doc_rdna_bad = json.loads(subprocess.check_output([WB, "doctor", rdna_bad, "--arch", "rdna2"], text=True))
assert doc_rdna_bad["proven"] == 1 and doc_rdna_bad["findings"][0]["rule"] == "gpu-missing-waitcnt" and len(doc_rdna_bad["findings"][0]["slice"]) == 2, doc_rdna_bad

rdna_ok = os.path.join(TMP, "rdna_ok.bin")
open(rdna_ok, "wb").write(struct.pack("<5I", gl_lo, gl_hi, wait0, vadd, endpgm))
doc_rdna_ok = json.loads(subprocess.check_output([WB, "doctor", rdna_ok, "--arch", "rdna2"], text=True))
assert doc_rdna_ok["proven"] == 0, doc_rdna_ok

# ---- D. Synthetic AArch64 ELF64 ET_CORE Crash Triage (OBSERVED core-null-deref) ----
core_path = os.path.join(TMP, "crash.core")
code_va = 0x401000
# ldr x0, [x1, #0x10] -> imm12 = 2 (scaled by 8 = 16), rn=1, rt=0 -> 0xf9400820
code_bytes = struct.pack("<2I", 0xf9400820, 0xd65f03c0)
prstatus = bytearray(392)
struct.pack_into("<I", prstatus, 12, 11)                 # pr_cursig = SIGSEGV (11)
struct.pack_into("<Q", prstatus, 112 + 1 * 8, 0)         # x1 = NULL (0x0)
struct.pack_into("<Q", prstatus, 112 + 248, 0x7fff0000)  # sp
struct.pack_into("<Q", prstatus, 112 + 256, code_va)     # pc = 0x401000
note_hdr = struct.pack("<3I", 5, len(prstatus), 1) + b"CORE\x00\x00\x00\x00" + bytes(prstatus)
ehdr_sz, phdr_sz = 64, 56
note_off = ehdr_sz + 2 * phdr_sz
code_off = (note_off + len(note_hdr) + 15) & ~15
ehdr = struct.pack("<16sHHIQQQIHHHHHH",
    b"\x7fELF\x02\x01\x01" + b"\x00"*9, 4, 183, 1, 0, ehdr_sz, 0, 0, ehdr_sz, phdr_sz, 2, 0, 0, 0)
ph_note = struct.pack("<IIQQQQQQ", 4, 0, note_off, 0, 0, len(note_hdr), len(note_hdr), 4)
ph_load = struct.pack("<IIQQQQQQ", 1, 5, code_off, code_va, code_va, len(code_bytes), len(code_bytes), 0x1000)
core_blob = bytearray(code_off + len(code_bytes))
core_blob[0:64] = ehdr
core_blob[64:120] = ph_note
core_blob[120:176] = ph_load
core_blob[note_off:note_off+len(note_hdr)] = note_hdr
core_blob[code_off:code_off+len(code_bytes)] = code_bytes
open(core_path, "wb").write(core_blob)

doc_core = json.loads(subprocess.check_output([WB, "doctor", core_path], text=True))
assert doc_core["observed"] == 1 and doc_core["findings"][0]["tier"] == "OBSERVED", doc_core
assert doc_core["findings"][0]["rule"] == "core-null-deref" and doc_core["findings"][0]["state"]["value"] == "0x10" and doc_core["findings"][0]["state"]["aux"] == 11, doc_core
print("  PASS: evidence-backed doctor (PROVEN Adreno ir3 sy/ss, RDNA2 waitcnt, A64 ABI clobber; OBSERVED ET_CORE null-deref EA=0x10)")

# ---- E. Resident Persistent MCP Server (`defogger-wb serve --mcp`) + 200-RPC Stress + Leak & Security Audit ----
p = subprocess.Popen([WB, "serve", "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1)
def send(obj, crlf=False):
    p.stdin.write(json.dumps(obj) + ("\r\n" if crlf else "\n"))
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

# Handshake + silent notifications + 8-tool catalog
p.stdin.write("\n  \r\n")
p.stdin.flush()
send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26"}}, crlf=True)
r = recv()
assert r["result"]["protocolVersion"] == "2025-03-26" and r["result"]["serverInfo"]["name"] == "defogger-wb", r
assert r["result"]["serverInfo"]["version"] == json.loads(
    subprocess.check_output([SAP, "version", "--json"]))["sapphire_version"], r
send({"jsonrpc": "2.0", "method": "notifications/initialized"})
send({"jsonrpc": "2.0", "id": "ping-1", "method": "ping"})
assert recv() == {"jsonrpc": "2.0", "id": "ping-1", "result": {}}
send({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
tlist = [t["name"] for t in recv()["result"]["tools"]]
assert tlist == ["defogger_open", "defogger_inspect", "defogger_context", "defogger_disas", "defogger_xrefs", "defogger_cfg", "defogger_decompile", "defogger_doctor", "defogger_equiv", "defogger_callgraph", "defogger_slice", "defogger_rename", "defogger_comment", "defogger_retype", "defogger_save_notes", "defogger_bindiff", "defogger_siggen", "defogger_sigmatch", "defogger_correlate", "defogger_patch_apply", "defogger_patch_undo", "defogger_patch_redo", "defogger_patch_diff", "defogger_patch_commit", "defogger_patch_list", "defogger_remediate", "defogger_eval", "defogger_type", "defogger_pm4", "defogger_perfetto", "defogger_remote"], tlist

# Open ./sapphire + cross-arch pair into persistent resident session
o_sap, e = tool(10, "defogger_open", {"path": SAP})
assert not e and o_sap["image_id"] == 1 and o_sap["functions"] >= 500, o_sap
o_a64, e = tool(11, "defogger_open", {"path": pair_a64, "sidecar": sc_a64})
o_x64, e = tool(12, "defogger_open", {"path": pair_x64, "sidecar": sc_x64})
assert not e and o_a64["has_sidecar"] is True and o_x64["has_sidecar"] is True

# Cross-architecture semantic equivalence over resident MCP!
eq_ok, e = tool(13, "defogger_equiv", {"image_a": o_a64["image_id"], "func_a": "add_pair", "image_b": o_x64["image_id"], "func_b": "add_pair"})
assert not e and eq_ok["status"] == "EQUIVALENT" and eq_ok["hash_a"] == eq_ok["hash_b"] and eq_ok["matched_ops"] == 2, eq_ok
eq_div, e = tool(14, "defogger_equiv", {"image_a": o_a64["image_id"], "func_a": "add_pair", "image_b": o_x64["image_id"], "func_b": "sub_pair"})
assert not e and eq_div["status"] == "DIVERGENT" and eq_div["div_va_a"] != "0x0" and eq_div["div_va_b"] != "0x0", eq_div

# Decompile (C + Hydro) + CFG + Xrefs
dc_c, e = tool(15, "defogger_decompile", {"image_id": o_a64["image_id"], "symbol": "add_pair", "style": "c"})
assert not e and "ret0 = arg0 + arg1;" in dc_c["code"] and "return ret0;" in dc_c["code"], dc_c
dc_h, e = tool(16, "defogger_decompile", {"image_id": o_x64["image_id"], "symbol": "add_pair", "style": "hydro"})
assert not e and "function add_pair" in dc_h["code"] and "ret0 = arg0 + arg1" in dc_h["code"], dc_h

# Adversarial JSON-RPC + stdin-steal + invalid id
p.stdin.write("{bad json\n")
p.stdin.flush()
assert recv()["error"]["code"] == -32700
p.stdin.write("[1,2,3]\n")
p.stdin.flush()
assert recv()["error"]["code"] == -32600
send({"jsonrpc": "2.0", "id": 20, "method": "tools/call", "params": {"name": "defogger_open", "arguments": {"path": "-"}}})
assert recv()["error"]["code"] == -32602
send({"jsonrpc": "2.0", "id": 21, "method": "tools/call", "params": {"name": "evil_tool", "arguments": {}}})
assert recv()["error"]["code"] == -32602
bad_id, is_e = tool(22, "defogger_inspect", {"image_id": 99999})
assert is_e is True and bad_id["ok"] is False

# 200 resident queries on 934 KB ./sapphire (0 re-analysis, <1ms/RPC, 0 fd/VMA leaks!)
fns, _ = tool(30, "defogger_inspect", {"image_id": 1, "kind": "functions", "limit": 10})
sample_va = fns["functions"][5]["va"]
def fds_vmas(pid):
    return len(os.listdir(f"/proc/{pid}/fd")), sum(1 for ln in open(f"/proc/{pid}/maps") if ln.rstrip().endswith(" 0"))
fd0, vma0 = fds_vmas(p.pid)
t0 = time.perf_counter()
for i in range(40):
    b = 100 + i * 5
    r, e = tool(b,     "defogger_inspect",   {"image_id": 1, "kind": "summary"})
    assert not e and r["functions"] == o_sap["functions"]
    r, e = tool(b + 1, "defogger_disas",     {"image_id": 1, "va": sample_va, "count": 16})
    assert not e and len(r["instructions"]) > 0
    r, e = tool(b + 2, "defogger_xrefs",     {"image_id": 1, "va": sample_va, "limit": 20})
    assert not e and isinstance(r["xrefs"], list)
    r, e = tool(b + 3, "defogger_cfg",       {"image_id": 1, "va": sample_va})
    assert not e and len(r["blocks"]) >= 1
    r, e = tool(b + 4, "defogger_decompile", {"image_id": 1, "va": sample_va, "style": "c"})
    assert not e and "{" in r["code"]
dt_ms = (time.perf_counter() - t0) * 1000.0
fd1, vma1 = fds_vmas(p.pid)
assert fd1 == fd0, f"FD leak: {fd0} -> {fd1}"
assert vma1 <= vma0 + 2, f"Anon VMA leak: {vma0} -> {vma1}"
print(f"  PASS: cross-arch equiv (A64<->X64 EQUIVALENT + DIVERGENT), decompile(C/Hydro), adversarial MCP & 200 resident queries on 934KB binary in {dt_ms:.1f}ms ({dt_ms/200:.2f}ms/RPC; fds={fd0}->{fd1}, vmas={vma0}->{vma1})")

p.stdin.close()
rc = p.wait(timeout=5)
err_txt = p.stderr.read()
assert rc == 0 and err_txt == "", (rc, err_txt)
print("  PASS: clean EOF exit (rc=0) & zero stderr noise")
PY

echo "=== ALL DEFOGGER WORKBENCH TESTS PASSED ==="
