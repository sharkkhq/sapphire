#!/usr/bin/env python3
"""
Secondary inspection script for:
1. x28 usage in std/gpu/
2. SP-trick breakdown (dynamic push/pop vs addr_stack vs other)
3. Exact native-only instruction sites inside class-(d) routines
4. adr target categories (strings, tables, function pointers)
5. Undocumented >6-arg / non-ABI-arg routines (entry live-in scan)
6. Routine-level SCCs and file-level call matrix for work-package ordering
7. AArch64 byte-delta estimate per class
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


def check_gpu_x28():
    print("=== 1. x28 IN std/gpu/ ===")
    for f in GPU_FILES:
        lines = (ROOT / f["file"]).read_text().splitlines()
        for i, l in enumerate(lines, 1):
            code = l.split("//")[0]
            if re.search(r'\b[wx]28\b', code, re.I):
                print(f"  {f['file']}:{i}: {l.strip()}")


def check_sp_tricks():
    print("\n=== 2. SP-TRICKS BREAKDOWN (src/*.asm) ===")
    cats = Counter()
    examples = defaultdict(list)
    for f in SRC_FILES:
        lines = (ROOT / f["file"]).read_text().splitlines()
        for r in f["routines"]:
            if r["sp_tricks"] == 0:
                continue
            for ln in range(r["start_line"], r["end_line"] + 1):
                s = lines[ln - 1].split("//")[0].strip()
                if not re.search(r'\bsp\b', s, re.I):
                    continue
                if re.search(r'\[\s*sp\s*,\s*-\d+\s*\]!', s, re.I) and not re.match(r'^(stp|ldp)\b', s, re.I):
                    cats["dyn_push"] += 1
                    if len(examples["dyn_push"]) < 5:
                        examples["dyn_push"].append(f"{f['file']}:{ln} ({r['name']}): {s}")
                elif re.search(r'\[\s*sp\s*\]\s*,\s*\d+', s, re.I) and not re.match(r'^(stp|ldp)\b', s, re.I):
                    cats["dyn_pop"] += 1
                    if len(examples["dyn_pop"]) < 5:
                        examples["dyn_pop"].append(f"{f['file']}:{ln} ({r['name']}): {s}")
                elif re.match(r'^add\s+x\d+\s*,\s*sp\s*,', s, re.I):
                    cats["addr_stack_buf"] += 1
                    if len(examples["addr_stack_buf"]) < 8:
                        examples["addr_stack_buf"].append(f"{f['file']}:{ln} ({r['name']}): {s}")
                elif re.match(r'^(mov|sub|add)\b', s, re.I) and not re.match(r'^(add|sub)\s+sp\s*,\s*sp\s*,', s, re.I):
                    cats["other_sp"] += 1
                    if len(examples["other_sp"]) < 8:
                        examples["other_sp"].append(f"{f['file']}:{ln} ({r['name']}): {s}")
    print("  Counts:", dict(cats))
    for k, exs in examples.items():
        print(f"  Examples [{k}]:")
        for e in exs:
            print(f"    {e}")


def check_d_native_density():
    print("\n=== 3. CLASS (d) NATIVE-ARM DENSITY (src/*.asm) ===")
    d_rtns = [r for r in SRC_ROUTINES if r["class"] == "d_native_arms"]
    tot_insns = sum(r["insn_sites"] for r in d_rtns)
    hard_ops_tot = 0
    hard_by_cat = Counter()
    also_spills = 0
    for r in d_rtns:
        c = r["constructs"]
        o = r["ops"]
        h = (c.get("div_mulh_clz", 0) + c.get("neon_fp", 0) + c.get("computed_br", 0) +
             o.get("adds", 0) + o.get("subs", 0) + o.get("adc", 0) + o.get("sbc", 0) + o.get("negs", 0) +
             c.get("var_shift", 0) + c.get("asr", 0))
        hard_ops_tot += h
        for k in ["div_mulh_clz", "computed_br", "var_shift", "asr"]:
            hard_by_cat[k] += c.get(k, 0)
        for k in ["adds", "subs", "adc", "sbc", "negs"]:
            hard_by_cat["carry_flags"] += o.get(k, 0)
        callee = [x for x in r["regs"] if 19 <= x <= 27]
        if len(callee) > 5 or r["sp_tricks"] > 0 or any(x >= 6 for x in r["doc_in_regs"]):
            also_spills += 1
    print(f"  Class (d) routines: {len(d_rtns)}, total insn sites: {tot_insns}")
    print(f"  Actual hard native-arm sites inside them: {hard_ops_tot} ({100*hard_ops_tot/tot_insns:.2f}% of class-d insns)")
    print(f"  Breakdown of hard sites: {dict(hard_by_cat)}")
    print(f"  Class (d) routines that ALSO need spills/paramrec: {also_spills} / {len(d_rtns)}")


def check_adr_targets():
    print("\n=== 4. ADR TARGET CATEGORIES (src/*.asm) ===")
    # Collect all data labels vs code labels
    code_labels = {(r["file"], r["name"]) for r in ALL_ROUTINES}
    cats = Counter()
    fn_ptr_sites = []
    for f in SRC_FILES:
        lines = (ROOT / f["file"]).read_text().splitlines()
        for i, l in enumerate(lines, 1):
            s = l.split("//")[0].strip()
            m = re.match(r'^(?:[A-Za-z_.]\w*:\s*)?adrp?\s+x\d+\s*,\s*([A-Za-z_.]\w*(?:\.[A-Za-z_]\w*)?)', s, re.I)
            if not m:
                continue
            tgt = m.group(1)
            if (f["file"], tgt) in code_labels or ("." in tgt and any(r["name"] == tgt.split(".")[1] for r in ALL_ROUTINES)):
                cats["code_fn_ptr"] += 1
                fn_ptr_sites.append(f"{f['file']}:{i}: {s}")
            elif tgt.startswith("."):
                cats["local_data"] += 1
            else:
                cats["global_data_or_str"] += 1
    print("  Counts:", dict(cats))
    print(f"  Code/fn-ptr adr sites ({len(fn_ptr_sites)}):")
    for x in fn_ptr_sites[:20]:
        print("   ", x)


def check_transitive_x28():
    print("\n=== 5. TRANSITIVE x28 USAGE (src/*.asm) ===")
    idx = {(r["file"], r["name"]): r for r in ALL_ROUTINES}
    uses_x28 = {(r["file"], r["name"]) for r in ALL_ROUTINES if 28 in r["regs"]}
    changed = True
    while changed:
        changed = False
        for key, r in idx.items():
            if key in uses_x28:
                continue
            for c in r["calls_out"]:
                res = tuple(c["resolved"]) if c.get("resolved") else None
                if res in uses_x28:
                    uses_x28.add(key)
                    changed = True
                    break
    src_direct = sum(1 for r in SRC_ROUTINES if 28 in r["regs"])
    src_trans = sum(1 for r in SRC_ROUTINES if (r["file"], r["name"]) in uses_x28)
    print(f"  src/ routines directly reading/writing x28: {src_direct} / {len(SRC_ROUTINES)}")
    print(f"  src/ routines transitively needing x28:     {src_trans} / {len(SRC_ROUTINES)}")
    print(f"  src/ routines completely state-independent: {len(SRC_ROUTINES) - src_trans} / {len(SRC_ROUTINES)}")


def check_file_call_matrix():
    print("\n=== 6. TOP CROSS-FILE CALL EDGES (for work-package slicing) ===")
    edges = Counter()
    for r in ALL_ROUTINES:
        cf = r["file"]
        for c in r["calls_out"]:
            res = c.get("resolved")
            if res and res[0] != cf and res[0].startswith(("src/", "std/")):
                edges[(cf, res[0])] += 1
    by_src = defaultdict(list)
    for (cf, tf), cnt in edges.items():
        by_src[cf].append((tf, cnt))
    for f in sorted(by_src):
        deps = ", ".join(f"{t.replace('src/','').replace('.asm','')}({n})" for t, n in sorted(by_src[f], key=lambda x: -x[1]))
        print(f"  {f:26s} -> {deps}")


def estimate_a64_byte_delta():
    """
    Reproducible AArch64 code-size delta estimate by mechanism:
    - Each class (a) mechanical routine: 0 bytes
    - Each class (b) routine:
      - frame save vs manual stp x29,x30: ~0 to +8B per non-leaf (if odd save count or locals)
      - adr -> addr (if adr.near not added): +4B per adr (3,394 * 4 = +13,576B); with addr.near: 0B!
      - alu_3op_diff (d = a; d += b): +4B per site
      - csel/cset (branchy rewrite if not native arm): +8B per site (0B if native arm)
      - non-SP pairs split: +4B per site
      - pre/post-index non-SP split: +4B per site
      - shifted_alu split: +4B per site
      - tbz/tbnz -> tst/and + cbz: +4B per site
    - Each class (c) spill routine:
      - ~2–4 extra ldr/str per spilled callee-saved reg (~16–32B per spilled reg)
      - dynamic push/pop -> static frame locals: saves ~0–8B (replaces [sp,-16]! with [sp,#off])
    """
    print("\n=== 7. AARCH64 BYTE-DELTA ESTIMATE COMPONENTS (src/*.asm) ===")
    c_tot = Counter()
    for r in SRC_ROUTINES:
        c_tot.update(r["constructs"])
    # Count spilled callee-saved regs (>5) across all src/ routines
    extra_callee_regs = sum(max(0, sum(1 for x in r["regs"] if 19 <= x <= 27) - 5) for r in SRC_ROUTINES)
    print(f"  Total excess callee-saved regs (>5) across all src/ routines: {extra_callee_regs}")
    print(f"  If addr.near is added: adr delta = 0 B (without addr.near: +{c_tot['adr_adrp']*4} B = +{c_tot['adr_adrp']*4/1024:.1f} KiB)")
    print(f"  alu_3op_diff ({c_tot['alu_3op_diff']} sites * 4 B): +{c_tot['alu_3op_diff']*4} B (+{c_tot['alu_3op_diff']*4/1024:.1f} KiB)")
    print(f"  shifted_alu  ({c_tot['shifted_alu']} sites * 4 B): +{c_tot['shifted_alu']*4} B (+{c_tot['shifted_alu']*4/1024:.1f} KiB)")
    print(f"  tbz_tbnz     ({c_tot['tbz_tbnz']} sites * 4 B): +{c_tot['tbz_tbnz']*4} B (+{c_tot['tbz_tbnz']*4/1024:.1f} KiB)")
    print(f"  pre_post_idx ({c_tot['pre_post_idx_nonsp']} sites * 4 B): +{c_tot['pre_post_idx_nonsp']*4} B (+{c_tot['pre_post_idx_nonsp']*4/1024:.1f} KiB)")
    print(f"  pairs_nonsp  ({c_tot['pairs_nonsp']} sites * 4 B): +{c_tot['pairs_nonsp']*4} B (+{c_tot['pairs_nonsp']*4/1024:.1f} KiB)")
    print(f"  spill reloads/stores ({extra_callee_regs} regs * ~6 accesses * 4 B): ~+{extra_callee_regs*24} B (+{extra_callee_regs*24/1024:.1f} KiB)")
    base_code_bytes = sum(r["insn_sites"] for r in SRC_ROUTINES) * 4
    print(f"  Approx baseline src/ code bytes ({sum(r['insn_sites'] for r in SRC_ROUTINES)} insns * 4 B): {base_code_bytes} B ({base_code_bytes/1024:.1f} KiB)")


if __name__ == "__main__":
    check_gpu_x28()
    check_sp_tricks()
    check_d_native_density()
    check_adr_targets()
    check_transitive_x28()
    check_file_call_matrix()
    estimate_a64_byte_delta()
