#!/usr/bin/env python3
"""Data-driven parallel strict contract proof runner for WP modules.

Reads tests/difftest/wp_contracts.json and verifies each entry across
--target aapcs64 and --target sysv_x64 on self-hosted ./sapphire (check) and
C17 seed ./bootstrap/sapphire in parallel.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import difflib
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, List, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import gen_env  # type: ignore  # noqa: E402


def _build_driver(root: Path, stage: Path, entry: dict) -> Path:
    lines: List[str] = list(entry.get("preamble", []))
    for mod in entry.get("modules", []):
        parts: List[str] = []
        if mod.get("prepend"):
            parts.append((root / mod["prepend"]).read_text(encoding="utf-8"))
        parts.append((root / mod["src"]).read_text(encoding="utf-8"))
        if mod.get("append"):
            parts.append((root / mod["append"]).read_text(encoding="utf-8"))
        out_mod = stage / f"mod_{mod['as']}.asm"
        out_mod.write_text("\n".join(parts) + "\n", encoding="utf-8")
        lines.append(f'include once "{out_mod}" as {mod["as"]}')

    inline = entry.get("inline_target")
    if inline:
        if inline.get("prepend"):
            lines.append((root / inline["prepend"]).read_text(encoding="utf-8"))
        lines.append((root / inline["src"]).read_text(encoding="utf-8"))
        if inline.get("append"):
            lines.append((root / inline["append"]).read_text(encoding="utf-8"))

    driver_name = entry.get("driver_name", "driver.asm")
    driver = stage / driver_name
    text = "\n".join(lines) + "\n"
    if re.search(r'(?m)^\s*(?:import|include(?:\s+once)?)\s+"[^"]*_env\.asm"\s+as\s+sapphire\b', text):
        text += "\nemit sapphire.abi_registry\n"
    driver.write_text(text, encoding="utf-8")
    return driver


def seed_contracts(report: str) -> str:
    # The transition seed predates 94d05ca9: AArch64 Hydro leaves advertise
    # x0..x5,x9,x10 instead of volatile_gp. Calls inherit that exact mask.
    # Compare only after both proofs succeed, and only adapt the new helpers.
    leaf = "{x0, x1, x2, x3, x4, x5, x9, x10, flags}"
    volatile = "{" + ", ".join(f"x{i}" for i in range(18)) + ", flags}"
    return "".join(
        line.replace(leaf, volatile)
        if line.startswith(("[PROVEN  ] profiles.", "[PROVEN  ] scan_common.", "[PROVEN  ] sysc.", "[PROVEN  ] alias_policy."))
        else line
        for line in report.splitlines(keepends=True)
    )


def _count_proven(out: str, prefix: str) -> int:
    pat = re.compile(r"^\[PROVEN  \] " + re.escape(prefix), re.M)
    return len(pat.findall(out))


def _has_bad_status(out: str, prefixes: List[str] | None = None) -> bool:
    for line in out.splitlines():
        if line.startswith("[VIOLATED") or line.startswith("[UNPROVEN"):
            if prefixes is None or any(p in line for p in prefixes):
                return True
    return False


def _run_one(
    root: Path,
    sapphire: Path,
    seed: Path,
    entry: dict,
    abi: str,
    env_dir: Path,
    driver: Path,
) -> Tuple[str, str, bool, str]:
    eid = entry["id"]
    expected: Dict[str, int] = entry.get("expected", {})
    req_zero = bool(entry.get("require_zero_findings", False))
    seed_mode = entry.get("seed_mode", "counts")

    cmd_sh = [
        str(sapphire), "check",
        "-I", str(env_dir), "-I", str(root), "-I", str(root / "src"),
        "--target", abi, "--contracts",
        str(driver),
    ]
    p_sh = subprocess.run(cmd_sh, capture_output=True, text=True)
    sh_out = p_sh.stdout + (("\n" + p_sh.stderr) if p_sh.stderr else "")
    if p_sh.returncode != 0:
        return eid, abi, False, f"FAIL {eid} ({abi}): selfhost rc={p_sh.returncode}\n{sh_out[-1200:]}"

    if _has_bad_status(sh_out):
        bad = "\n".join(l for l in sh_out.splitlines() if l.startswith(("[VIOLATED", "[UNPROVEN")) or "findings" in l)
        return eid, abi, False, f"FAIL {eid} ({abi}): selfhost VIOLATED/UNPROVEN\n{bad}"

    if req_zero and "0 violated, 0 unproven, 0 findings" not in sh_out:
        return eid, abi, False, f"FAIL {eid} ({abi}): missing '0 violated, 0 unproven, 0 findings'\n{sh_out[-800:]}"

    counts_desc: List[str] = []
    for pref, want in expected.items():
        got = _count_proven(sh_out, pref)
        counts_desc.append(f"{pref.rstrip('.')}={got}/{want}")
        if got != want:
            return eid, abi, False, f"FAIL {eid} ({abi}): selfhost {pref} got {got}, expected {want}"

    if seed_mode != "none":
        if seed_mode == "diff_exact_strict_hide_imm":
            cmd_seed = [str(seed), "check", "-I", str(env_dir), "-I", str(root), "-I", str(root / "src"), "--target", abi, "--contracts", "--hide", "smaller-immediate"]
        else:
            cmd_seed = [str(seed), "advise", "--no-lint", "--no-fmt", "-I", str(env_dir), "-I", str(root), "-I", str(root / "src"), "--target", abi, "--contracts"]
        cmd_seed.append(str(driver))
        p_seed = subprocess.run(cmd_seed, capture_output=True, text=True)
        if p_seed.returncode != 0:
            return eid, abi, False, f"FAIL {eid} ({abi}): seed rc={p_seed.returncode}\n{(p_seed.stdout + p_seed.stderr)[-1200:]}"

        seed_out = seed_contracts(p_seed.stdout)
        if seed_mode == "counts":
            prefixes = list(expected.keys())
            if _has_bad_status(seed_out, prefixes):
                return eid, abi, False, f"FAIL {eid} ({abi}): seed VIOLATED/UNPROVEN on target modules"
            for pref, want in expected.items():
                got = _count_proven(seed_out, pref)
                if got != want:
                    return eid, abi, False, f"FAIL {eid} ({abi}): seed {pref} got {got}, expected {want}"
        elif seed_mode == "diff_brackets":
            sh_b = [l for l in p_sh.stdout.splitlines() if l.startswith("[")]
            sd_b = [l for l in seed_out.splitlines() if l.startswith("[")]
            if sh_b != sd_b:
                diff = "\n".join(difflib.unified_diff(sd_b, sh_b, fromfile="seed", tofile="selfhost", lineterm=""))
                return eid, abi, False, f"FAIL {eid} ({abi}): seed != selfhost bracket output\n{diff[:1200]}"
        elif seed_mode == "diff_exact_strict_hide_imm":
            if p_sh.stdout != seed_out:
                diff = "\n".join(
                    difflib.unified_diff(
                        seed_out.splitlines(), p_sh.stdout.splitlines(),
                        fromfile="seed", tofile="selfhost", lineterm="",
                    )
                )
                return eid, abi, False, f"FAIL {eid} ({abi}): seed != selfhost exact output\n{diff[:1200]}"

    summary = ", ".join(counts_desc) if counts_desc else entry["label"]
    return eid, abi, True, f"  PASS: {eid} ({abi}): {summary} PROVEN"


def main() -> int:
    ap = argparse.ArgumentParser(description="Parallel WP strict contract proof runner")
    ap.add_argument("--manifest", type=Path, default=SCRIPT_DIR / "wp_contracts.json")
    ap.add_argument("--sapphire", type=Path, default=Path("./sapphire"))
    ap.add_argument("--seed", type=Path, default=Path("./bootstrap/sapphire"))
    ap.add_argument("--root", type=Path, default=SCRIPT_DIR.parent.parent)
    ap.add_argument("--only", nargs="*", default=None, help="Run only matching entry IDs")
    ap.add_argument("-j", "--jobs", type=int, default=min(os.cpu_count() or 4, 16))
    args = ap.parse_args()

    root = args.root.resolve()
    sapphire = (root / args.sapphire) if not args.sapphire.is_absolute() else args.sapphire
    seed = (root / args.seed) if not args.seed.is_absolute() else args.seed
    entries = json.loads(args.manifest.read_text(encoding="utf-8"))
    if args.only:
        only_set = set(args.only)
        entries = [e for e in entries if e["id"] in only_set]

    tmp_base = Path("/tmp/opencode") if Path("/tmp/opencode").is_dir() else Path(tempfile.gettempdir())
    with tempfile.TemporaryDirectory(prefix="ky_wp_contracts_", dir=tmp_base) as td:
        stage_root = Path(td)
        # Materialize all *_env.asm overlays once into a shared read-only env dir.
        shared_env = stage_root / "env"
        gen_env.materialize_all(root, shared_env)

        tasks: List[Tuple[dict, str, Path, Path]] = []
        for entry in entries:
            estage = stage_root / f"d_{entry['id']}"
            estage.mkdir(parents=True, exist_ok=True)
            driver = _build_driver(root, estage, entry)
            for abi in ("aapcs64", "sysv_x64"):
                tasks.append((entry, abi, shared_env, driver))

        results: List[Tuple[str, str, bool, str]] = []
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as ex:
            futs = [
                ex.submit(_run_one, root, sapphire, seed, entry, abi, ed, driver)
                for entry, abi, ed, driver in tasks
            ]
            for fut in concurrent.futures.as_completed(futs):
                results.append(fut.result())

        # Deterministic output order
        order = {(e["id"], abi): i for i, (e, abi, _, _) in enumerate(tasks)}
        results.sort(key=lambda r: order[(r[0], r[1])])
        ok = True
        for _, _, passed, msg in results:
            print(msg, flush=True)
            if not passed:
                ok = False
        return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
