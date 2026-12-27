#!/usr/bin/env python3
"""Generate complete difftest sapphire environment files from src/sapphire.asm.

Single source of truth:
  All canonical constants, enums (Tok / TOK_*, ExprKind / EXPR_*, SymKind,
  StmtKind), and structs (State / ST_*, Token / TK_*, Expr / EX_*, Module,
  Symbol, Stmt, RegRec, ContractDecl, ...) are extracted live from
  src/sapphire.asm (lines before host_main:).

Per-WP overlay files (tests/difftest/fixtures/*_env.asm) declare only:
  - Optional `// @extends <other_env.asm>` (inherits constant overrides only)
  - Compact State / struct / enum overrides needed by existing .spec layouts
  - Test-only State telemetry slots (e.g. ST_REG_ARR, ST_TST_CALLS)
  - Optional helper routines (e.g. wp9_env.asm's lookup_abi_tag/lookup_gpu_tag)

Adding a token, constant, enum variant, struct, or State field to
src/sapphire.asm automatically propagates to every difftest environment without
editing any fixture.
"""

from __future__ import annotations

import argparse
import re
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

_CONST_RE = re.compile(r"^([A-Z][A-Z0-9_]*)\s*=\s*(.+?)\s*$")
_EXTENDS_RE = re.compile(r"^//\s*@extends\s+(\S+)\s*$")
_BLOCK_START_RE = re.compile(r"^(enum|struct)\s+([A-Za-z_][A-Za-z0-9_]*)\s*$")


def _strip_comment(line: str) -> str:
    idx = line.find("//")
    return line[:idx] if idx >= 0 else line


def parse_sapphire_decls(sapphire_path: Path) -> Tuple[List[Tuple[str, str, List[str]]], List[Tuple[str, str]]]:
    """Parse canonical src/state.asm (if present) + src/sapphire.asm up to host_main: into (blocks, consts).

    blocks: list of (kind, name, lines) for each `enum`/`struct` block.
    consts: list of (name, expr) for each top-level `NAME = expr` declaration.
    """
    blocks: List[Tuple[str, str, List[str]]] = []
    consts: List[Tuple[str, str]] = []
    sources: List[Path] = []
    state_path = sapphire_path.parent / "state.asm"
    if state_path.exists():
        sources.append(state_path)
    aliases_path = sapphire_path.parent / "state_aliases.asm"
    if aliases_path.exists():
        sources.append(aliases_path)
    sources.append(sapphire_path)

    for src_path in sources:
        in_block: Optional[Tuple[str, str, List[str]]] = None
        skip_darwin = False
        for raw in src_path.read_text(encoding="utf-8").splitlines():
            if raw.startswith("host_main:"):
                break
            code = _strip_comment(raw).strip()
            if in_block is not None:
                in_block[2].append(raw)
                if code == "end":
                    blocks.append(in_block)
                    in_block = None
                continue
            if code == "if_abi darwin_a64":
                skip_darwin = True
                continue
            if skip_darwin:
                if code == "else":
                    skip_darwin = False
                elif code == "end":
                    skip_darwin = False
                continue
            if code in ("else", "end"):
                continue
            if not code:
                continue
            m_blk = _BLOCK_START_RE.match(code)
            if m_blk:
                in_block = (m_blk.group(1), m_blk.group(2), [raw])
                continue
            if code.startswith(("org ", "include ", "import ", "assert ", "alias ")):
                continue
            m_c = _CONST_RE.match(code)
            if m_c:
                if src_path != state_path and m_c.group(2) == f"st.{m_c.group(1)}":
                    continue
                consts.append((m_c.group(1), m_c.group(2)))

    return blocks, consts


def parse_overlay(
    env_path: Path,
    fixtures_dir: Path,
    seen: Optional[Set[Path]] = None,
) -> Tuple[Dict[str, str], List[str], List[str]]:
    """Parse an overlay file and its @extends chain.

    Returns (consts_map, const_order, trailing_lines).
    Only the leaf overlay's trailing_lines (contracts/code/data) are included;
    @extends inherits constant overrides only.
    """
    if seen is None:
        seen = set()
    resolved = env_path.resolve()
    if resolved in seen:
        raise ValueError(f"cyclic @extends in {env_path}")
    seen.add(resolved)

    consts_map: Dict[str, str] = {}
    const_order: List[str] = []
    trailing_lines: List[str] = []

    lines = env_path.read_text(encoding="utf-8").splitlines()
    in_trailing = False

    for raw in lines:
        if in_trailing:
            trailing_lines.append(raw)
            continue
        stripped = raw.strip()
        m_ext = _EXTENDS_RE.match(stripped)
        if m_ext:
            parent_path = fixtures_dir / m_ext.group(1)
            p_map, p_order, _ = parse_overlay(parent_path, fixtures_dir, seen)
            for k in p_order:
                if k not in consts_map:
                    const_order.append(k)
                consts_map[k] = p_map[k]
            continue
        code = _strip_comment(raw).strip()
        if not code:
            continue
        m_c = _CONST_RE.match(code)
        if m_c:
            name, expr = m_c.group(1), m_c.group(2)
            if name not in consts_map:
                const_order.append(name)
            consts_map[name] = expr
            continue
        # First non-constant statement begins trailing code/contracts/labels.
        in_trailing = True
        trailing_lines.append(raw)

    return consts_map, const_order, trailing_lines


def _max_st_offset(consts_map: Dict[str, str]) -> Optional[int]:
    """Return the maximum integer ST_* offset in consts_map, or None if none."""
    max_off: Optional[int] = None
    for k, v in consts_map.items():
        if not k.startswith("ST_"):
            continue
        try:
            val = int(v, 0)
        except ValueError:
            continue
        if max_off is None or val > max_off:
            max_off = val
    return max_off


def render_env(root: Path, env_path: Path) -> str:
    """Render a complete, self-contained env .asm from src/sapphire.asm + overlay."""
    sapphire_path = root / "src" / "sapphire.asm"
    fixtures_dir = root / "tests" / "difftest" / "fixtures"

    blocks, ky_consts = parse_sapphire_decls(sapphire_path)
    ov_map, ov_order, trailing = parse_overlay(env_path, fixtures_dir)

    override_names = set(ov_map.keys())
    max_st = _max_st_offset(ov_map)
    compact_state = max_st is not None
    next_st_off = ((max_st + 8 + 7) // 8) * 8 if compact_state else 0

    out: List[str] = [
        f"// Auto-generated from src/sapphire.asm + {env_path.name} by tests/difftest/gen_env.py",
        'import "std/abi/linux.asm" as lsys',
        "",
    ]

    for _kind, _name, blk_lines in blocks:
        out.extend(blk_lines)
        out.append("")

    for name, expr in ky_consts:
        if name in override_names:
            continue
        if compact_state and name.startswith("ST_") and expr.startswith("State."):
            if name == "ST_SIZE":
                continue  # emitted after all auto-placed ST_* slots
            out.append(f"{name} = {next_st_off}")
            next_st_off += 8
        else:
            out.append(f"{name} = {expr}")

    if compact_state and "ST_SIZE" not in override_names:
        out.append(f"ST_SIZE = {next_st_off}")

    if ov_order:
        out.append("")
        out.append(f"// ---- Overlay overrides from {env_path.name} ----")
        for name in ov_order:
            out.append(f"{name} = {ov_map[name]}")

    if "FMT_ELF64_OBJ" not in override_names:
        out.append("FMT_ELF64_OBJ = FMT_OBJECT")  # frozen pre-COFF reference sources

    if trailing:
        out.append("")
        out.extend(trailing)

    # Shared ABI profile registry from src/abi_profiles.asm. Inline it inside the
    # environment (renaming module-qualified constants to the environment's own
    # unqualified constants) so both import-style and include-style env fixtures
    # expose the same aliases as src/sapphire.asm without duplicating tables.
    has_custom_lookup = any(
        re.match(r"\s*(?:contract\s+lookup_abi_tag\b|lookup_abi_tag\s*:)", line)
        for line in trailing
    )
    prof_src = (root / "src" / "abi_profiles.asm").read_text(encoding="utf-8")
    prof_src = prof_src.replace("sapphire.", "").replace("sys.strcaseeq", "abi_strcaseeq")
    sc_src = (root / "tests" / "difftest" / "fixtures" / "sys_strcaseeq.asm").read_text(encoding="utf-8")
    sc_src = sc_src.replace("contract strcaseeq", "contract abi_strcaseeq").replace("\nstrcaseeq:", "\nabi_strcaseeq:")
    out.extend([
        "",
        "// ---- Shared ABI profile registry (src/abi_profiles.asm) ----",
        "region abi_registry",
        sc_src.rstrip("\n"),
        prof_src.rstrip("\n"),
        "end",
        "alias abi_profile = get",
        "alias abi_matches = matches",
        "alias abi_mask = mask",
        "alias portable_profiles = portable",
    ])
    if not has_custom_lookup:
        out.append("alias lookup_abi_tag = lookup")

    out.append("")
    return "\n".join(out)


def materialize_all(root: Path, out_root: Path) -> Path:
    """Materialize all tests/difftest/fixtures/*_env.asm under out_root.

    Writes each generated file to:
      out_root / "tests/difftest/fixtures/<name>"
    so passing `-I out_root -I root` to sapphire resolves every env import/include
    to its live-generated version.
    """
    fixtures_dir = root / "tests" / "difftest" / "fixtures"
    dst_dir = out_root / "tests" / "difftest" / "fixtures"
    dst_dir.mkdir(parents=True, exist_ok=True)
    for env_path in sorted(fixtures_dir.glob("*_env.asm")):
        text = render_env(root, env_path)
        (dst_dir / env_path.name).write_text(text, encoding="utf-8")
    return dst_dir


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate difftest sapphire env files from src/sapphire.asm")
    ap.add_argument("--root", type=Path, default=Path("."), help="Repository root")
    ap.add_argument("--out-dir", type=Path, required=True, help="Output root for -I include tree")
    ap.add_argument("env", nargs="*", type=Path, help="Specific overlay(s) to generate (default: all *_env.asm)")
    args = ap.parse_args()

    root = args.root.resolve()
    if args.env:
        dst_dir = args.out_dir / "tests" / "difftest" / "fixtures"
        dst_dir.mkdir(parents=True, exist_ok=True)
        for ep in args.env:
            full = ep if ep.is_absolute() else (root / ep)
            (dst_dir / full.name).write_text(render_env(root, full), encoding="utf-8")
    else:
        materialize_all(root, args.out_dir)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
