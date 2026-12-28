#!/usr/bin/env python3
"""Milestone 6: Silicon L0 & Typed L1 Migration Inventory Generator & Gate.

Generates and checks the full accounting of every stdlib module (and every one
of the 475 baseline L1 modules from pre-Milestone-6 `std/manifest.toml`) across:
  - canonical source (.hydro vs .asm)
  - layer (L0 / L1 / L2) and kind (data / silicon / code)
  - public facades
  - resolved dependency graph (forbidden upward edges & cycles)
  - target coverage
  - consumers & test scripts
  - remaining exact machine operations
  - disposition / migration wave
"""

import argparse
import collections
import json
import os
import re
import subprocess
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = ROOT / "std" / "manifest.toml"
BASELINE_PATH = ROOT / "docs" / "milestone6-baseline-l1.json"
INVENTORY_JSON = ROOT / "docs" / "milestone6-inventory.json"
INVENTORY_MD = ROOT / "docs" / "milestone6-inventory.md"

IMP_RE = re.compile(r'^\s*(?:import|include(?:\s+once)?)\s+"([^"]+)"', re.M)
FACADE_PATHS = {
    "std/json.hydro",
    "std/toml.hydro",
    "std/regex.hydro",
    "std/gpu/backend.asm",
    "std/bifrost/auto.asm",
    "std/bifrost/static.asm",
    "std/host_exe.asm",
}
LAYER_RANK = {"L0": 0, "L1": 1, "L2": 2}


def strip_comments(text: str) -> str:
    out = []
    for line in text.splitlines():
        in_str = False
        esc = False
        cut = len(line)
        i = 0
        while i < len(line):
            ch = line[i]
            if in_str:
                if esc:
                    esc = False
                elif ch == "\\":
                    esc = True
                elif ch == '"':
                    in_str = False
            else:
                if ch == '"':
                    in_str = True
                elif ch == "/" and i + 1 < len(line) and line[i + 1] == "/":
                    cut = i
                    break
            i += 1
        out.append(line[:cut])
    return "\n".join(out)


def load_manifest(toml_bytes: bytes) -> dict[str, dict]:
    data = tomllib.loads(toml_bytes.decode("utf-8"))
    return {m["path"]: m for m in data.get("module", [])}


def resolve_import(src_path: str, raw: str, all_paths: set[str]) -> str | None:
    if raw.endswith(".hydro"):
        raw = raw[:-6] + ".asm"
    if raw in all_paths:
        return raw
    rel = os.path.normpath(os.path.join(os.path.dirname(src_path), raw))
    if rel in all_paths:
        return rel
    if ("std/" + raw) in all_paths:
        return "std/" + raw
    return None


def detect_exact_ops(clean_text: str) -> list[str]:
    ops = []
    checks = [
        ("sys_trap", r"\b(?:sys_trap|syscall)\b|svc\s+#"),
        ("if_arch", r"\bif_arch\b"),
        ("if_abi", r"\bif_abi\b"),
        ("simd_requires", r"\brequires\s*="),
        ("cpuid_mrs", r"\b(?:cpuid|xgetbv|mrs|rdtsc)\b"),
        ("atomic_fence", r"\b(?:lock\s+|dmb\b|dsb\b|ldaxr\b|stlxr\b|mfence\b|lfence\b|sfence\b|casal\b)"),
        ("inline_asm", r"\basm\s+portable\b"),
        ("raw_emit_bytes", r"\b(?:db|byte|dd|dq)\s+0x"),
    ]
    for name, pat in checks:
        if re.search(pat, clean_text):
            ops.append(name)
    return ops


def detect_target_coverage(path: str, clean_text: str) -> str:
    for suf in ("sysv_x64", "win64_x64", "darwin_x64", "aapcs64", "win64_a64", "darwin_a64"):
        if f"_abi{suf}" in path:
            return suf
    if "std/i386/" in path:
        return "i386"
    has_x86 = "if_arch x86" in clean_text
    has_a64 = "if_arch aarch64" in clean_text
    has_else = re.search(r"^\s*else\b", clean_text, re.M) is not None
    if has_x86 and not has_a64 and not has_else:
        return "x86_64"
    if has_a64 and not has_x86 and not has_else:
        return "aarch64"
    return "portable_6abi"


def build_consumer_and_test_index(all_paths: set[str]):
    consumers: dict[str, set[str]] = collections.defaultdict(set)
    tests: dict[str, set[str]] = collections.defaultdict(set)
    scan_dirs = ["std", "src", "tools", "examples", "tests"]

    for d in scan_dirs:
        base = ROOT / d
        if not base.exists():
            continue
        for fp in base.rglob("*"):
            if not fp.is_file():
                continue
            if fp.suffix not in (".asm", ".hydro", ".sh", ".py"):
                continue
            rel = str(fp.relative_to(ROOT))
            rel_norm = rel[:-6] + ".asm" if rel.endswith(".hydro") else rel
            try:
                txt = fp.read_text("utf-8", errors="ignore")
            except OSError:
                continue
            if fp.suffix in (".asm", ".hydro"):
                clean = strip_comments(txt)
                for raw in IMP_RE.findall(clean):
                    tgt = resolve_import(rel, raw, all_paths)
                    if tgt and tgt != rel_norm:
                        if rel.startswith("tests/"):
                            tests[tgt].add(rel)
                        else:
                            consumers[tgt].add(rel)
            else:
                for m in re.findall(r'std/[A-Za-z0-9_./-]+\.(?:asm|hydro)', txt):
                    tgt = m[:-6] + ".asm" if m.endswith(".hydro") else m
                    if tgt in all_paths and tgt != rel_norm:
                        if rel.startswith("tests/"):
                            tests[tgt].add(rel)
                        else:
                            consumers[tgt].add(rel)
    return consumers, tests


def classify_disposition(path: str, baseline_layer: str | None, cur_layer: str, cur_kind: str, has_hydro: bool) -> str:
    if cur_layer == "L0":
        return "reclassify_l0_silicon" if cur_kind == "silicon" else "reclassify_l0_data"
    if cur_layer == "L2":
        return "reclassify_l2" if baseline_layer == "L1" else "l2_runtime"
    if has_hydro:
        return "hydro_canonical"
    if path == "std/i386/heap.asm":
        return "l1_i386_32bit_exception"
    parts = path.split("/")
    top = parts[1] if len(parts) > 2 else "(root)"
    if top in ("alloc", "arch") or path in ("std/mem.hydro", "std/mem_simd.hydro", "std/str.hydro", "std/algo.hydro", "std/cli.hydro", "std/fmt.hydro", "std/fmt_float.hydro"):
        return "port_wave1_alloc_byte"
    if top in ("ds",) or path in ("std/scan.hydro", "std/unicode.hydro"):
        return "port_wave2_scan_ds"
    if top in ("parse", "enc", "json", "toml", "regex", "unicode") or path in ("std/parse.hydro", "std/json.hydro", "std/toml.hydro", "std/toml_writer.hydro", "std/regex.hydro", "std/pe64.hydro"):
        return "port_wave3_parse_enc_facade"
    if top in ("hash", "crypto"):
        return "port_wave4_hash_crypto"
    if top in ("math", "compress", "audio", "image", "draw2d", "font", "vex", "scene", "video", "time"):
        return "port_wave5_math_media"
    return "port_wave6_gpu_other"


def generate_inventory():
    cur_mods = load_manifest(MANIFEST_PATH.read_bytes())
    all_paths = set(cur_mods.keys())

    missing_files = []
    if BASELINE_PATH.exists():
        baseline_data = json.loads(BASELINE_PATH.read_text("utf-8"))
        baseline_layers = baseline_data["layers"]
        baseline_missing = False
    else:
        baseline_layers = {p: m["layer"] for p, m in cur_mods.items()}
        baseline_missing = True

    edges: dict[str, list[str]] = {}
    clean_cache: dict[str, str] = {}
    for p in sorted(all_paths):
        fp = ROOT / p
        if not fp.exists():
            missing_files.append(p)
            txt = ""
        else:
            txt = fp.read_text("utf-8", errors="ignore")
        clean = strip_comments(txt)
        clean_cache[p] = clean
        deps = []
        seen = set()
        for raw in IMP_RE.findall(clean):
            tgt = resolve_import(p, raw, all_paths)
            if tgt and tgt != p and tgt not in seen:
                seen.add(tgt)
                deps.append(tgt)
        hp = ROOT / (p[:-4] + ".hydro")
        if hp.exists():
            hclean = strip_comments(hp.read_text("utf-8", errors="ignore"))
            for raw in IMP_RE.findall(hclean):
                tgt = resolve_import(p, raw, all_paths)
                if tgt and tgt != p and tgt not in seen:
                    seen.add(tgt)
                    deps.append(tgt)
        edges[p] = sorted(deps)

    # Reverse facade map
    facade_of: dict[str, list[str]] = collections.defaultdict(list)
    for fac in sorted(FACADE_PATHS):
        if fac in edges:
            for d in edges[fac]:
                facade_of[d].append(fac)

    # Forbidden upward layer edges
    forbidden_edges = []
    for src, dsts in sorted(edges.items()):
        sr = LAYER_RANK[cur_mods[src]["layer"]]
        for dst in dsts:
            dr = LAYER_RANK[cur_mods[dst]["layer"]]
            if dr > sr:
                forbidden_edges.append({
                    "src": src,
                    "src_layer": cur_mods[src]["layer"],
                    "dst": dst,
                    "dst_layer": cur_mods[dst]["layer"],
                })

    # Cycle detection (3-color DFS)
    color: dict[str, int] = {}
    cycles = []

    def dfs(u: str, stack: list[str]):
        color[u] = 1
        for v in edges.get(u, []):
            c = color.get(v, 0)
            if c == 1:
                cycles.append(stack[stack.index(v):] + [v])
            elif c == 0:
                dfs(v, stack + [v])
        color[u] = 2

    for u in sorted(all_paths):
        if color.get(u, 0) == 0:
            dfs(u, [u])

    consumers, tests = build_consumer_and_test_index(all_paths)

    records = []
    for p in sorted(all_paths):
        m = cur_mods[p]
        hydro_p = p[:-4] + ".hydro"
        has_hydro = (ROOT / hydro_p).exists()
        cur_layer = m["layer"]
        cur_kind = m.get("kind", "data" if cur_layer == "L0" else "code")
        base_layer = baseline_layers.get(p)
        clean = clean_cache[p]
        disp = classify_disposition(p, base_layer, cur_layer, cur_kind, has_hydro)
        pub_fac = ["self"] if p in FACADE_PATHS else sorted(facade_of.get(p, []))
        rec = {
            "path": p,
            "version": m["version"],
            "baseline_layer": base_layer,
            "current_layer": cur_layer,
            "kind": cur_kind,
            "canonical_source": hydro_p if has_hydro else p,
            "public_facade": pub_fac,
            "dependencies": edges[p],
            "target_coverage": detect_target_coverage(p, clean),
            "consumer_count": len(consumers.get(p, ())),
            "consumers_sample": sorted(consumers.get(p, ()))[:5],
            "tests": sorted(tests.get(p, ()))[:5],
            "exact_ops": detect_exact_ops(clean),
            "disposition": disp,
        }
        records.append(rec)

    baseline_l1 = sorted(p for p, lyr in baseline_layers.items() if lyr == "L1")
    rec_by_path = {r["path"]: r for r in records}
    unaccounted = [p for p in baseline_l1 if p not in rec_by_path]

    disp_counts = collections.Counter(rec_by_path[p]["disposition"] for p in baseline_l1 if p in rec_by_path)
    layer_kind_counts = collections.Counter((r["current_layer"], r["kind"]) for r in records)

    summary = {
        "total_modules": len(records),
        "baseline_missing": baseline_missing,
        "missing_files": missing_files,
        "baseline_l1_total": len(baseline_l1),
        "unaccounted_baseline_l1": unaccounted,
        "forbidden_edge_count": len(forbidden_edges),
        "cycle_count": len(cycles),
        "layer_kind_counts": {f"{k[0]}:{k[1]}": v for k, v in sorted(layer_kind_counts.items())},
        "baseline_l1_dispositions": dict(sorted(disp_counts.items())),
        "l1_hydro_canonical": sum(1 for r in records if r["current_layer"] == "L1" and r["canonical_source"].endswith(".hydro")),
        "l1_asm_remaining": sum(1 for r in records if r["current_layer"] == "L1" and not r["canonical_source"].endswith(".hydro")),
    }
    return {
        "summary": summary,
        "forbidden_edges": forbidden_edges,
        "cycles": cycles,
        "modules": records,
    }


def write_markdown(inv: dict):
    s = inv["summary"]
    lines = [
        "# Milestone 6: Silicon L0 & Typed L1 Migration Inventory",
        "",
        "Generated by `python3 tools/std_l1_inventory.py --write`.",
        "",
        "## Summary",
        "",
        f"- **Total stdlib modules:** {s['total_modules']}",
        f"- **Baseline L1 modules tracked:** {s['baseline_l1_total']} (unaccounted: {len(s['unaccounted_baseline_l1'])})",
        f"- **Current L1 Hydro-canonical:** {s['l1_hydro_canonical']}",
        f"- **Current L1 assembly-only remaining:** {s['l1_asm_remaining']}",
        f"- **Forbidden upward layer edges:** {s['forbidden_edge_count']}",
        f"- **Import cycles:** {s['cycle_count']}",
        "",
        "### Layer & Kind Breakdown",
        "",
        "| Layer:Kind | Count |",
        "|---|---:|",
    ]
    for k, v in s["layer_kind_counts"].items():
        lines.append(f"| `{k}` | {v} |")
    lines += [
        "",
        "### Baseline L1 Accounting Delta (475 Original L1 Modules)",
        "",
        "| Disposition | Count |",
        "|---|---:|",
    ]
    for k, v in s["baseline_l1_dispositions"].items():
        lines.append(f"| `{k}` | {v} |")

    lines += [
        "",
        "### Moved / Reclassified Baseline L1 Modules",
        "",
        "| Module | Baseline | Current | Kind | Disposition |",
        "|---|---|---|---|---|",
    ]
    for r in inv["modules"]:
        if r["baseline_layer"] == "L1" and r["current_layer"] != "L1":
            lines.append(
                f"| `{r['path']}` | {r['baseline_layer']} | {r['current_layer']} | `{r['kind']}` | `{r['disposition']}` |"
            )

    lines += [
        "",
        "### Full Baseline L1 Module Accounting",
        "",
        "| Module | Layer/Kind | Canonical | Target | Deps | Consumers | Exact Ops | Disposition |",
        "|---|---|---|---|---:|---:|---|---|",
    ]
    for r in inv["modules"]:
        if r["baseline_layer"] == "L1" or r["current_layer"] == "L1":
            ops = ",".join(r["exact_ops"]) if r["exact_ops"] else "-"
            lines.append(
                f"| `{r['path']}` | `{r['current_layer']}:{r['kind']}` | `{r['canonical_source']}` | `{r['target_coverage']}` | {len(r['dependencies'])} | {r['consumer_count']} | `{ops}` | `{r['disposition']}` |"
            )
    INVENTORY_MD.write_text("\n".join(lines) + "\n", encoding="utf-8")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--write-baseline", action="store_true")
    ap.add_argument("--write", action="store_true")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--allow-violations", action="store_true")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    if args.write_baseline:
        raw = subprocess.check_output(["git", "show", "HEAD:std/manifest.toml"], cwd=ROOT)
        base = load_manifest(raw)
        BASELINE_PATH.write_text(
            json.dumps(
                {
                    "commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT).decode().strip(),
                    "layers": {p: m["layer"] for p, m in sorted(base.items())},
                },
                indent=2,
                sort_keys=True,
            ) + "\n",
            encoding="utf-8",
        )
        print(f"Wrote baseline ({len(base)} modules) to {BASELINE_PATH.relative_to(ROOT)}")

    inv = generate_inventory()
    if args.write:
        INVENTORY_JSON.write_text(json.dumps(inv, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        write_markdown(inv)
        print(f"Wrote {INVENTORY_JSON.relative_to(ROOT)} and {INVENTORY_MD.relative_to(ROOT)}")

    if args.json:
        print(json.dumps(inv["summary"], indent=2, sort_keys=True))
    else:
        s = inv["summary"]
        print(
            f"inventory: total={s['total_modules']} baseline_l1={s['baseline_l1_total']} "
            f"l1_hydro={s['l1_hydro_canonical']} l1_asm_remaining={s['l1_asm_remaining']} "
            f"forbidden_edges={s['forbidden_edge_count']} cycles={s['cycle_count']}"
        )

    if args.check:
        s = inv["summary"]
        errs = []
        if s["baseline_missing"]:
            errs.append(f"baseline snapshot missing: {BASELINE_PATH.relative_to(ROOT)}")
        if s["missing_files"]:
            errs.append(f"missing manifest module files: {s['missing_files']}")
        if s["unaccounted_baseline_l1"]:
            errs.append(f"unaccounted baseline L1 modules: {s['unaccounted_baseline_l1']}")
        if s["forbidden_edge_count"] and not args.allow_violations:
            errs.append(f"{s['forbidden_edge_count']} forbidden upward layer edges")
        if s["cycle_count"] and not args.allow_violations:
            errs.append(f"{s['cycle_count']} import cycles")
        bad_silicon = [
            r["path"] for r in inv["modules"]
            if r["current_layer"] == "L0" and r["kind"] == "silicon" and not r["exact_ops"]
        ]
        if bad_silicon and not args.allow_violations:
            errs.append(f"L0:silicon modules without irreducible silicon ops: {bad_silicon}")
        if errs:
            for e in errs:
                print(f"error: {e}", file=sys.stderr)
            sys.exit(1)


if __name__ == "__main__":
    main()
