#!/usr/bin/env python3
"""
Detailed breakdown generator reading .cache/migration/census.json
and performing secondary source scans (flags-as-return, live-in regs,
cross-file call graph SCCs, language gaps, and byte-delta estimates).

Usage:
    python3 tools/migration/report_details.py
"""

import json
import re
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path("/home/sky/Projects/sapphire")
DATA = json.loads(Path(".cache/migration/census.json").read_text())

SRC_FILES = [f for f in DATA["files"] if not f["is_gpu"]]
GPU_FILES = [f for f in DATA["files"] if f["is_gpu"]]
ALL_ROUTINES = [r for f in DATA["files"] for r in f["routines"]]
SRC_ROUTINES = [r for f in SRC_FILES for r in f["routines"]]
GPU_ROUTINES = [r for f in GPU_FILES for r in f["routines"]]


def scan_flags_as_return():
    """Check if any `bl target` is followed by b.<cc>/csel/cset without an intervening flag-setter."""
    bcond = re.compile(r'^\s*(b\.(?:eq|ne|cs|hs|cc|lo|mi|pl|vs|vc|hi|ls|ge|lt|gt|le)|csel|cset|cinc|csinc)\b', re.I)
    bl_re = re.compile(r'^\s*bl\s+([A-Za-z_][\w.]*)', re.I)
    hits = []
    for f in DATA["files"]:
        lines = (ROOT / f["file"]).read_text().splitlines()
        for i, line in enumerate(lines):
            s = line.split("//")[0].strip()
            m = bl_re.match(s)
            if m:
                # look ahead to next non-empty non-comment line
                for j in range(i + 1, min(i + 5, len(lines))):
                    ns = lines[j].split("//")[0].strip()
                    if not ns:
                        continue
                    if bcond.match(ns):
                        hits.append((f["file"], i + 1, m.group(1), j + 1, ns))
                    break
    return hits


def scan_non_abi_inputs_and_multi_returns():
    """Inspect doc comments AND contracts for >6 args, non-ABI arg regs, and multi-returns."""
    gt6 = []
    non_abi_in = []
    multi_ret = []
    for r in ALL_ROUTINES:
        din = r["doc_in_regs"]
        dout = r["doc_out_regs"]
        # Also check contract inputs/outputs if present
        c = r.get("contract") or {}
        if any(x >= 6 for x in din):
            gt6.append(r)
        if any(x >= 8 for x in din):
            non_abi_in.append(r)
        if len(dout) >= 2 or any(x >= 1 for x in dout):
            multi_ret.append(r)
    return gt6, non_abi_in, multi_ret


def scan_file_call_graph():
    """Build file-level directed call graph (caller_file -> callee_file) and compute SCCs / topo order."""
    edges = Counter()
    for r in ALL_ROUTINES:
        cf = r["file"]
        for call in r["calls_out"]:
            res = call.get("resolved")
            if res and res[0] != cf:
                edges[(cf, res[0])] += 1
    return edges


def tarjan_scc(nodes, adj):
    index = 0
    stack = []
    on_stack = set()
    indices = {}
    lowlink = {}
    sccs = []

    def strongconnect(v):
        nonlocal index
        indices[v] = index
        lowlink[v] = index
        index += 1
        stack.append(v)
        on_stack.add(v)
        for w in adj.get(v, []):
            if w not in indices:
                strongconnect(w)
                lowlink[v] = min(lowlink[v], lowlink[w])
            elif w in on_stack:
                lowlink[v] = min(lowlink[v], indices[w])
        if lowlink[v] == indices[v]:
            scc = []
            while True:
                w = stack.pop()
                on_stack.remove(w)
                scc.append(w)
                if w == v:
                    break
            sccs.append(scc)

    for v in nodes:
        if v not in indices:
            strongconnect(v)
    return sccs


def main():
    print("GIT HEAD:", DATA["git_head"])

    # 1. Per-file table
    print("\n=== PER-FILE SUMMARY ===")
    hdr = f"{'File':28s} {'LOC':>6s} {'Rtns':>4s} {'Insns':>6s} {'Ctr':>3s} | {'(a)':>3s} {'(b)':>3s} {'(c)':>3s} {'(d)':>3s} {'(e)':>3s} | {'x28':>3s} {'s>5':>3s} {'adr':>4s} {'csel':>4s} {'pNS':>3s} {'svc':>3s}"
    print(hdr)
    print("-" * len(hdr))
    for f in DATA["files"]:
        rs = f["routines"]
        insns = sum(r["insn_sites"] for r in rs)
        ctrs = sum(1 for r in rs if r["has_contract"])
        cls = Counter(r["class"] for r in rs)
        x28_r = sum(1 for r in rs if 28 in r["regs"])
        sgt5 = sum(1 for r in rs if sum(1 for x in r["regs"] if 19 <= x <= 27) > 5)
        adr = sum(r["constructs"].get("adr_adrp", 0) for r in rs)
        csel = sum(r["constructs"].get("csel_cset", 0) for r in rs)
        pns = sum(r["constructs"].get("pairs_nonsp", 0) for r in rs)
        svc = sum(r["constructs"].get("svc", 0) for r in rs)
        print(f"{f['file']:28s} {f['loc']:6d} {len(rs):4d} {insns:6d} {ctrs:3d} | "
              f"{cls['a_mechanical']:3d} {cls['b_reg_remap']:3d} {cls['c_spills_paramrec']:3d} {cls['d_native_arms']:3d} {cls['e_host_spine']:3d} | "
              f"{x28_r:3d} {sgt5:3d} {adr:4d} {csel:4d} {pns:3d} {svc:3d}")

    # 2. Register usage across src/ routines
    print("\n=== REGISTER USAGE (src/*.asm, 535 routines) ===")
    reg_rtns = Counter()
    for r in SRC_ROUTINES:
        for reg in r["regs"]:
            reg_rtns[reg] += 1
    for grp_name, rng in [
        ("arg/ret (x0..x5)", range(0, 6)),
        ("leftover vol (x6..x8)", range(6, 9)),
        ("t0..t1 (x9..x10)", range(9, 11)),
        ("leftover vol (x11..x18)", range(11, 19)),
        ("s0..s4 (x19..x23)", range(19, 24)),
        ("s5/pinned-conflict (x24)", [24]),
        ("leftover callee (x25..x27)", range(25, 28)),
        ("pin state (x28)", [28]),
        ("fp/lr (x29..x30)", [29, 30]),
    ]:
        items = ", ".join(f"x{k}:{reg_rtns[k]}" for k in rng)
        print(f"  {grp_name:28s}: {items}")

    x29_np = [(r["file"], r["name"], r["start_line"], r["x29_nonpro"]) for r in SRC_ROUTINES if r["x29_nonpro"] > 0]
    x30_np = [(r["file"], r["name"], r["start_line"], r["x30_nonpro"]) for r in SRC_ROUTINES if r["x30_nonpro"] > 0]
    sp_tr = [(r["file"], r["name"], r["start_line"], r["sp_tricks"], r["sp_trick_lines"][:2]) for r in SRC_ROUTINES if r["sp_tricks"] > 0]
    print(f"  x29 non-prologue routines: {len(x29_np)} -> {x29_np[:10]}")
    print(f"  x30 non-prologue routines: {len(x30_np)} -> {x30_np[:10]}")
    print(f"  SP-trick routines: {len(sp_tr)} (total sites: {sum(x[3] for x in sp_tr)})")
    for x in sp_tr[:15]:
        print("   ", x)

    # 3. Syscalls
    print("\n=== ALL SYSCALL SITES ===")
    for r in ALL_ROUTINES:
        for ln, sc in r["syscalls"]:
            print(f"  {r['file']}:{ln} ({r['name']}): {sc}")

    # 4. Hard native ops breakdown
    print("\n=== HARD NATIVE OPS (src/*.asm) ===")
    for op_name in ["udiv", "sdiv", "umulh", "smulh", "clz", "rbit", "rev", "rev16", "rev32",
                    "adds", "subs", "adc", "sbc", "negs", "br", "blr", "asr"]:
        hits = [(r["file"], r["name"], r["start_line"], r["ops"][op_name])
                for r in SRC_ROUTINES if r["ops"].get(op_name, 0) > 0]
        if hits:
            tot = sum(h[3] for h in hits)
            print(f"  {op_name:8s}: {tot:4d} sites in {len(hits):3d} routines -> {hits[:6]}")
    # NEON/FP
    fp_hits = [(r["file"], r["name"], r["start_line"], r["constructs"].get("neon_fp", 0))
               for r in ALL_ROUTINES if r["constructs"].get("neon_fp", 0) > 0]
    print(f"  neon_fp : {len(fp_hits)} routines -> {fp_hits}")

    # 5. Flags as return values
    print("\n=== FLAGS-AS-RETURN CHECK ===")
    fl_hits = scan_flags_as_return()
    print(f"  Found {len(fl_hits)} sites:")
    for h in fl_hits[:20]:
        print("   ", h)

    # 6. >6 args, non-ABI inputs, multi-returns
    gt6, non_abi_in, multi_ret = scan_non_abi_inputs_and_multi_returns()
    print(f"\n=== INTERFACE INVENTORY ===")
    print(f"  >6 arg routines (doc-comment x6/x7+): {len(gt6)} (src: {sum(1 for r in gt6 if not r['file'].startswith('std/'))}, gpu: {sum(1 for r in gt6 if r['file'].startswith('std/'))})")
    for r in gt6:
        print(f"    {r['file']}:{r['start_line']} {r['name']} in={r['doc_in_regs']} callers={r['callers_count']} insns={r['insn_sites']}")
    print(f"  Non-ABI input regs (x8+ in doc comment): {len(non_abi_in)}")
    for r in non_abi_in:
        print(f"    {r['file']}:{r['start_line']} {r['name']} in={r['doc_in_regs']}")
    print(f"  Multi-return routines (doc comment): {len(multi_ret)}")
    by_ret_shape = Counter(tuple(r["doc_out_regs"]) for r in multi_ret)
    print("    Return shapes:", dict(by_ret_shape))
    for r in multi_ret:
        if len(r["doc_out_regs"]) > 2 or any(x >= 2 for x in r["doc_out_regs"]):
            print(f"    >2-ret or non-x0/x1 ret: {r['file']}:{r['start_line']} {r['name']} out={r['doc_out_regs']}")

    # 7. Call graph summary & SCCs
    print("\n=== CALL GRAPH & FILE DEPENDENCIES ===")
    edges = scan_file_call_graph()
    adj = defaultdict(set)
    in_deg = Counter()
    for (cf, tf), cnt in edges.items():
        if tf in {f["file"] for f in DATA["files"]}:
            adj[cf].add(tf)
            in_deg[tf] += 1
    nodes = [f["file"] for f in DATA["files"]]
    sccs = tarjan_scc(nodes, adj)
    print(f"  Total cross-file call edges: {sum(edges.values())} across {len(edges)} file pairs")
    print("  File SCCs (topological bottom-up order, leaves first):")
    for idx, scc in enumerate(sccs):
        deps = sorted({t for f in scc for t in adj.get(f, set()) if t not in scc})
        print(f"    SCC {idx:2d}: {scc}  --> calls {deps}")

    # 8. Leaf routines count
    leaves_src = [r for r in SRC_ROUTINES if len(r["calls_out"]) == 0]
    print(f"\n  Leaf routines in src/: {len(leaves_src)} / {len(SRC_ROUTINES)} ({sum(r['insn_sites'] for r in leaves_src)} insns)")
    leaves_gpu = [r for r in GPU_ROUTINES if len(r["calls_out"]) == 0]
    print(f"  Leaf routines in std/gpu/: {len(leaves_gpu)} / {len(GPU_ROUTINES)} ({sum(r['insn_sites'] for r in leaves_gpu)} insns)")

    # 9. Indirect calls (blr)
    blrs = [(r["file"], r["name"], c["line"], c["target"]) for r in ALL_ROUTINES for c in r["calls_out"] if c["kind"] == "blr"]
    print(f"  Indirect calls (blr): {len(blrs)} -> {blrs}")

    # 10. Language gap construct counts
    print("\n=== LANGUAGE GAP CONSTRUCT COUNTS (src/*.asm + std/gpu/*.asm) ===")
    gap_keys = ["adr_adrp", "pairs_sp", "pairs_nonsp", "alu_3op_diff", "alu_3op_alias_rhs",
                "logic_imm", "shifted_alu", "shifted_mem", "large_imm", "csel_cset",
                "bitfield_other", "zr_use", "tbz_tbnz", "var_shift", "pre_post_idx_nonsp",
                "asr", "div_mulh_clz", "flags_consumer", "w_ops"]
    src_c = Counter()
    gpu_c = Counter()
    for r in SRC_ROUTINES:
        src_c.update(r["constructs"])
    for r in GPU_ROUTINES:
        gpu_c.update(r["constructs"])
    for k in gap_keys:
        print(f"  {k:22s}: src={src_c[k]:5d}  gpu={gpu_c[k]:5d}  total={src_c[k]+gpu_c[k]:5d}")

    # Also break down bitfield_other into individual mnemonics
    bf_ops = Counter()
    for r in ALL_ROUTINES:
        for op in ["ubfx", "sbfx", "bfi", "bfxil", "bic", "orn", "eon", "ror", "extr",
                   "sxtb", "sxth", "sxtw", "uxtb", "uxth", "uxtw", "madd", "msub", "neg", "mvn",
                   "lslv", "lsrv", "asrv", "smull", "umull"]:
            if r["ops"].get(op, 0):
                bf_ops[op] += r["ops"][op]
    print("  bitfield_other breakdown:", dict(bf_ops.most_common()))


if __name__ == "__main__":
    main()
