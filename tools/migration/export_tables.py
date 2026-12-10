#!/usr/bin/env python3
"""
Export full per-routine inventory TSV (.cache/migration/routines.tsv)
and verify edge cases (core_decl->sapphire calls, undocumented >6-arg routines,
language gap examples, and exact work-package sizes).

Usage:
    python3 tools/migration/export_tables.py
"""

import csv
import json
import re
from collections import Counter
from pathlib import Path

ROOT = Path("/home/sky/Projects/sapphire")
DATA = json.loads(Path(".cache/migration/census.json").read_text())
ALL_ROUTINES = [r for f in DATA["files"] for r in f["routines"]]


def export_tsv():
    out_path = Path(".cache/migration/routines.tsv")
    fields = [
        "file", "name", "start_line", "end_line", "class", "insn_sites",
        "has_contract", "callers", "calls_out", "uses_x28",
        "arg_regs", "t_regs", "s0_s4_regs", "s5_x24", "leftover_vol", "leftover_callee",
        "sp_tricks", "adr", "csel_cset", "flags_cons", "pairs_sp", "pairs_nonsp",
        "svc", "div_mulh_clz", "var_shift", "asr", "computed_br",
        "alu_3op_diff", "shifted_alu", "logic_imm", "large_imm", "bitfield_other", "tbz_tbnz",
        "doc_in_regs", "doc_out_regs"
    ]
    with out_path.open("w", newline="") as fp:
        w = csv.DictWriter(fp, fieldnames=fields, delimiter="\t")
        w.writeheader()
        for r in ALL_ROUTINES:
            regs = set(r["regs"])
            c = r["constructs"]
            w.writerow({
                "file": r["file"],
                "name": r["name"],
                "start_line": r["start_line"],
                "end_line": r["end_line"],
                "class": r["class"],
                "insn_sites": r["insn_sites"],
                "has_contract": int(r["has_contract"]),
                "callers": r["callers_count"],
                "calls_out": len(r["calls_out"]),
                "uses_x28": int(28 in regs),
                "arg_regs": ",".join(f"x{x}" for x in sorted(regs) if 0 <= x <= 5),
                "t_regs": ",".join(f"x{x}" for x in sorted(regs) if 9 <= x <= 10),
                "s0_s4_regs": ",".join(f"x{x}" for x in sorted(regs) if 19 <= x <= 23),
                "s5_x24": int(24 in regs),
                "leftover_vol": ",".join(f"x{x}" for x in sorted(regs) if (6 <= x <= 8) or (11 <= x <= 18)),
                "leftover_callee": ",".join(f"x{x}" for x in sorted(regs) if 25 <= x <= 27),
                "sp_tricks": r["sp_tricks"],
                "adr": c.get("adr_adrp", 0),
                "csel_cset": c.get("csel_cset", 0),
                "flags_cons": c.get("flags_consumer", 0),
                "pairs_sp": c.get("pairs_sp", 0),
                "pairs_nonsp": c.get("pairs_nonsp", 0),
                "svc": c.get("svc", 0),
                "div_mulh_clz": c.get("div_mulh_clz", 0),
                "var_shift": c.get("var_shift", 0),
                "asr": c.get("asr", 0),
                "computed_br": c.get("computed_br", 0),
                "alu_3op_diff": c.get("alu_3op_diff", 0),
                "shifted_alu": c.get("shifted_alu", 0),
                "logic_imm": c.get("logic_imm", 0),
                "large_imm": c.get("large_imm", 0),
                "bitfield_other": c.get("bitfield_other", 0),
                "tbz_tbnz": c.get("tbz_tbnz", 0),
                "doc_in_regs": ",".join(f"x{x}" for x in r["doc_in_regs"]),
                "doc_out_regs": ",".join(f"x{x}" for x in r["doc_out_regs"]),
            })
    print(f"Wrote {len(ALL_ROUTINES)} routines to {out_path}")


def check_core_decl_sapphire():
    print("\n=== core_decl -> sapphire calls ===")
    for r in ALL_ROUTINES:
        if r["file"] == "src/core_decl.asm":
            for c in r["calls_out"]:
                if c.get("resolved") and c["resolved"][0] == "src/sapphire.asm":
                    print(f"  {r['file']}:{c['line']} ({r['name']}) -> {c['target']}")


def check_undoc_gt6():
    """Find routines whose entry block reads x6/x7 before writing them, not already in doc_in_regs."""
    print("\n=== UNDOCUMENTED x6/x7 LIVE-IN CHECK (src/*.asm) ===")
    reg_re = re.compile(r'(?<![\w.])([wx])(30|[12][0-9]|[0-9])(?!\w)', re.I)
    hits = []
    for f in DATA["files"]:
        if f["is_gpu"]:
            continue
        lines = (ROOT / f["file"]).read_text().splitlines()
        for r in f["routines"]:
            if any(x >= 6 for x in r["doc_in_regs"]):
                continue
            written = set()
            read_before = set()
            for ln in range(r["start_line"], min(r["end_line"] + 1, r["start_line"] + 25)):
                s = lines[ln - 1].split("//")[0].strip()
                if not s or s.startswith("."):
                    if s.startswith(".") and not s.startswith(".."):
                        break
                    continue
                if ":" in s and not s.startswith(("mov", "ldr", "str")):
                    s = s.split(":", 1)[1].strip()
                    if not s:
                        continue
                toks = s.split(None, 1)
                op = toks[0].lower()
                args = toks[1] if len(toks) > 1 else ""
                if op in ("b", "bl", "cbz", "cbnz", "tbz", "tbnz", "ret", "br", "blr") or op.startswith("b."):
                    # reads args then ends basic block
                    for _, rn in reg_re.findall(args):
                        rn = int(rn)
                        if rn not in written:
                            read_before.add(rn)
                    break
                parts = [p.strip() for p in args.split(",")]
                if op in ("stp", "str", "strb", "strh", "cmp", "cmn", "tst"):
                    for _, rn in reg_re.findall(args):
                        rn = int(rn)
                        if rn not in written:
                            read_before.add(rn)
                elif parts:
                    # dst is parts[0] (or parts[0], parts[1] for ldp)
                    dst_n = 2 if op == "ldp" else 1
                    src_str = ",".join(parts[dst_n:])
                    for _, rn in reg_re.findall(src_str):
                        rn = int(rn)
                        if rn not in written:
                            read_before.add(rn)
                    for p in parts[:dst_n]:
                        for _, rn in reg_re.findall(p):
                            written.add(int(rn))
            live_hi = sorted(x for x in read_before if x in (6, 7, 8))
            if live_hi:
                hits.append((f["file"], r["start_line"], r["name"], live_hi, r["callers_count"]))
    print(f"  Found {len(hits)} additional routines reading x6/x7/x8 in entry block:")
    for h in hits:
        print("   ", h)


def check_sapphire_routines():
    print("\n=== src/sapphire.asm routines ===")
    for f in DATA["files"]:
        if f["file"] == "src/sapphire.asm":
            for r in f["routines"]:
                print(f"  {r['name']:25s} L{r['start_line']}-{r['end_line']} insns={r['insn_sites']} cls={r['class']} callers={r['callers_count']}")


def check_gpu_reachability():
    print("\n=== std/gpu/ routines called from src/ ===")
    for r in ALL_ROUTINES:
        if r["file"].startswith("std/gpu/"):
            src_callers = [c for c in r["callers"] if c["caller"][0].startswith("src/")]
            if src_callers:
                print(f"  {r['file']}:{r['start_line']} {r['name']} <- {src_callers}")


if __name__ == "__main__":
    export_tsv()
    check_core_decl_sapphire()
    check_undoc_gt6()
    check_sapphire_routines()
    check_gpu_reachability()
