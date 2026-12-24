#!/usr/bin/env python3
"""Mechanically verify docs/bifrost-capabilities.json.

Cross-checks the published capability matrix against the machine-readable sources
so a doc claim can never drift from the assembly it describes:

  * std/bifrost/drivers/features.asm   composed per-driver capability flags (per ABI variant)
  * std/bifrost/types.asm              CapFlags / SHADER_OP_* / QFLAG_* / IsaId / ExecMode vocabularies
  * std/gpu/**                         the target lowering backend that must implement each shader op
  * tests/test_*.sh                    the evidence file referenced by every entry

Exit status 0 means every invariant below holds:

  1. The matrix is valid JSON and names exactly the drivers composed in features.asm.
  2. Per-driver `flags` equal the tracked operations actually set in features.asm, for every
     ABI variant, and `composed_flags` equals the union of those variants.
  3. No generation advertises a `hydro_lowering` shader op that features.asm or its exec_mode
     contradicts, and every advertised op is implemented by that generation's lowering sources.
  4. Ops listed in `hydro_lowering_withheld` are implemented but genuinely not advertised.
  5. No generation with `hardware` unknown/unsupported claims a live device; unsupported
     hardware and `model` exec_mode never advertise shader lowering.
  6. Queue families agree with the driver: same exec_mode, operations drawn from composed flags.
  7. Every Ergo work-around cites existing evidence and test files.

Usage: python3 tools/check_bifrost_caps.py [--matrix <path>] [--quiet]
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MATRIX = ROOT / "docs/bifrost-capabilities.json"
FEATURES = ROOT / "std/bifrost/drivers/features.asm"
TYPES = ROOT / "std/bifrost/types.asm"

EXEC_MODES = ("native", "host_emulation", "model")
HARDWARE = ("verified", "unknown", "unsupported")
QUEUE_KINDS = ("gfx", "compute")
WORKAROUND_LAYERS = ("core", "core+ergo", "driver", "ergo", "ergo+driver")

# Target generations that may legally advertise native image stores.
IMAGE_STORE_TARGETS = {("AMD", "rdna2"), ("AMD", "rdna3")}

# A shader op is advertised only when the lowering backend implements every token here.
SHADER_OP_TOKENS = {
    "workgroup_shared": ("SH_OP_STORE_SHARED_U32", "SH_OP_LOAD_SHARED_U32", "SH_OP_BARRIER"),
    "image_store": ("SH_OP_IMAGE_STORE",),
    "image_store_vec4": ("SH_OP_IMAGE_STORE",),
    "derivatives": ("SH_OP_DDX", "SH_OP_DDY"),
    "atomics": ("SH_OP_ATOMIC_ADD_U32",),
    "fp16": ("SH_OP_PACK_F16", "SH_OP_F16_LO_TO_F32", "SH_OP_F16_HI_TO_F32"),
    "subgroup": ("SUBGROUP",),
    "int64": ("INT64",),
}

# A shader op also requires the matching driver capability flag in features.asm.
SHADER_OP_FLAG = {
    "workgroup_shared": "WORKGROUP_SHARED",
    "fp16": "HDR16F",
    "derivatives": "GFX",
}

REQUIRED_DRIVER_KEYS = ("flags", "exec_mode", "composed_flags", "execution", "evidence", "test", "queues", "generations")
REQUIRED_GENERATION_KEYS = (
    "id", "isa", "hardware", "encoder", "lowering_sources", "driver_mode",
    "hydro_lowering", "last_live_device", "evidence", "test",
)
REQUIRED_WORKAROUND_KEYS = ("id", "layer", "drivers", "core_hook", "summary", "replaced_by", "evidence", "test")


class Checker:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.checks = 0

    def check(self, ok: bool, message: str) -> bool:
        self.checks += 1
        if not ok:
            self.errors.append(message)
        return ok

    def require(self, path: Path, message: str) -> bool:
        return self.check(path.is_file(), f"{message}: missing {rel(path)}")


def rel(path: Path) -> str:
    try:
        return str(path.relative_to(ROOT))
    except ValueError:
        return str(path)


# ---------------------------------------------------------------- assembly parsing

def parse_enums(text: str) -> dict[str, dict[str, int]]:
    enums: dict[str, dict[str, int]] = {}
    for match in re.finditer(r"^enum (\w+)\n(.*?)^end", text, re.S | re.M):
        members: dict[str, int] = {}
        for raw in match.group(2).splitlines():
            line = raw.split("//")[0].strip()
            if not line:
                continue
            name, _, value = line.partition("=")
            members[name.strip()] = int(value.strip())
        enums[match.group(1)] = members
    return enums


def parse_cap_aliases(text: str) -> dict[str, int]:
    """`CAP_X = <n>` shorthands that mirror CapFlags members."""
    aliases: dict[str, int] = {}
    for raw in text.splitlines():
        match = re.match(r"(CAP_[A-Z0-9_]+)\s*=\s*(\d+)", raw.strip())
        if match:
            aliases[match.group(1)[len("CAP_"):]] = int(match.group(2))
    return aliases


def parse_scalars(text: str, prefix: str) -> list[str]:
    return sorted(set(re.findall(rf"^{prefix}[A-Z0-9_]+", text, re.M)))


def parse_features(text: str, flags: dict[str, int], abi: str) -> dict[str, int]:
    """Evaluate the composed driver masks in features.asm for one ABI.

    The file composes named aggregates (`_graphics`) into upper-case driver symbols and
    may branch on `if_abi`. Anything else is an unexpected construct and is an error.
    """
    env: dict[str, int] = {}
    drivers: dict[str, int] = {}
    skipping: list[bool] = []
    for raw in text.splitlines():
        line = raw.split("//")[0].strip()
        if not line or line.startswith(("import ", "module_version ")):
            continue
        if line.startswith("if_abi "):
            taken = line.split()[1] == abi
            skipping.append(not taken)
            continue
        if line == "else":
            if not skipping:
                raise ValueError("features.asm: 'else' outside if_abi")
            skipping[-1] = not skipping[-1]
            continue
        if line == "end":
            if not skipping:
                raise ValueError("features.asm: 'end' outside if_abi")
            skipping.pop()
            continue
        name, sep, expr = line.partition("=")
        if not sep:
            raise ValueError(f"features.asm: unsupported line {line!r}")
        if any(skipping):
            continue
        value = 0
        for term in expr.split("|"):
            token = term.strip()
            if token.isdigit():
                value |= int(token)
            elif token.startswith("bt.CapFlags."):
                value |= flags[token.split(".")[-1]]
            elif token.startswith("bt.CAP_"):
                value |= flags[token.split(".")[-1][len("CAP_"):]]
            elif token in env:
                value |= env[token]
            else:
                raise ValueError(f"features.asm: unknown term {token!r}")
        env[name.strip()] = value
        if name.strip().isupper():
            drivers[name.strip()] = value
    if skipping:
        raise ValueError("features.asm: unterminated if_abi")
    return drivers


def names_for(value: int, flags: dict[str, int]) -> set[str]:
    return {name for name, bit in flags.items() if bit and value & bit == bit}


def _token_satisfied(token: str, tokens: set[str]) -> bool:
    """Exact SH_OP_* match, or any token containing an abstract family name."""
    if token.startswith("SH_OP_"):
        return token in tokens
    return any(token in candidate for candidate in tokens)


def sh_op_tokens(paths: list[Path]) -> set[str]:
    tokens: set[str] = set()
    for path in paths:
        if path.is_file():
            tokens |= set(re.findall(r"SH_OP_[A-Z0-9_]+", path.read_text()))
    return tokens


# ---------------------------------------------------------------- verification

def verify(matrix_path: Path, quiet: bool = False) -> int:
    checker = Checker()
    if not checker.check(matrix_path.is_file(), f"matrix not found: {matrix_path}"):
        print(f"FAIL: {matrix_path} is missing", file=sys.stderr)
        return 1

    try:
        matrix = json.loads(matrix_path.read_text())
    except json.JSONDecodeError as error:
        print(f"FAIL: {rel(matrix_path)} is not valid JSON: {error}", file=sys.stderr)
        return 1

    types_text = TYPES.read_text()
    enums = parse_enums(types_text)
    cap_flags: dict[str, int] = dict(enums.get("CapFlags", {}))
    cap_flags.update(parse_cap_aliases(types_text))
    isa_ids = set(enums.get("IsaId", {}))
    exec_constants = set(parse_scalars(types_text, "EXEC_"))
    shader_vocab = {name[len("SHADER_OP_"):].lower() for name in parse_scalars(types_text, "SHADER_OP_")}
    queue_flag_vocab = {name[len("QFLAG_"):] for name in parse_scalars(types_text, "QFLAG_")}

    checker.check(bool(cap_flags), "std/bifrost/types.asm: CapFlags enum not found")
    checker.check(bool(shader_vocab), "std/bifrost/types.asm: SHADER_OP_* vocabulary not found")
    checker.check(bool(isa_ids), "std/bifrost/types.asm: IsaId enum not found")
    for mode in ("NATIVE", "HOST_EMULATION", "MODEL"):
        checker.check(f"EXEC_{mode}" in exec_constants, f"std/bifrost/types.asm: EXEC_{mode} missing")

    for key in ("schema", "vocabulary", "operations", "drivers", "ergo_workarounds"):
        checker.check(key in matrix, f"matrix: missing top-level key {key!r}")
    if checker.errors:
        return report(checker, quiet)

    operations: dict[str, dict] = matrix["operations"]
    for op in operations:
        checker.check(
            op in cap_flags and cap_flags[op] != 0,
            f"operations: {op!r} has no matching bt.CAP_* flag in std/bifrost/types.asm",
        )

    # --- features.asm composition
    features_text = FEATURES.read_text()
    variants: dict[str, dict[str, int]] = {}
    for abi in ("aapcs64", "other"):
        try:
            variants[abi] = parse_features(features_text, cap_flags, abi)
        except (ValueError, KeyError) as error:
            checker.check(False, f"std/bifrost/drivers/features.asm: {error}")
            return report(checker, quiet)

    composed_union = {name: variants["aapcs64"][name] | variants["other"][name] for name in variants["other"]}
    composed_common = {name: variants["aapcs64"][name] & variants["other"][name] for name in variants["other"]}
    aapcs64_only = {name: variants["aapcs64"][name] & ~variants["other"][name] for name in variants["other"]}

    drivers: dict[str, dict] = matrix["drivers"]
    checker.check(
        set(drivers) == set(composed_common),
        f"drivers: matrix has {sorted(drivers)}, features.asm composes {sorted(composed_common)}",
    )
    checker.check(
        set(matrix["vocabulary"].get("exec_mode", {})) == set(EXEC_MODES),
        f"vocabulary.exec_mode: {sorted(matrix['vocabulary'].get('exec_mode', {}))} != {sorted(EXEC_MODES)}",
    )
    checker.check(
        set(matrix["vocabulary"].get("hardware", {})) == set(HARDWARE),
        f"vocabulary.hardware: {sorted(matrix['vocabulary'].get('hardware', {}))} != {sorted(HARDWARE)}",
    )
    core_commands: dict[str, list[str]] = matrix["vocabulary"].get("core_commands", {})
    checker.check(
        set(core_commands) == set(QUEUE_KINDS),
        f"vocabulary.core_commands: must define exactly {sorted(QUEUE_KINDS)}",
    )

    tracked = set(operations)
    tracked_mask = 0
    for op in tracked:
        tracked_mask |= cap_flags.get(op, 0)

    for name, driver in drivers.items():
        where = f"drivers.{name}"
        if not checker.check(all(key in driver for key in REQUIRED_DRIVER_KEYS),
                             f"{where}: missing keys {[k for k in REQUIRED_DRIVER_KEYS if k not in driver]}"):
            continue
        if name not in composed_common:
            continue  # already reported by the driver-set check

        # 2. Flags must match features.asm exactly.
        for abi, composed in variants.items():
            expected = names_for(composed[name] & tracked_mask, cap_flags) & tracked
            actual = set(driver["flags"])
            checker.check(
                actual == expected,
                f"{where}.flags: matrix {sorted(actual)} != features.asm({abi}) {sorted(expected)}",
            )
        checker.check(
            len(driver["flags"]) == len(set(driver["flags"])),
            f"{where}.flags: duplicate entries",
        )
        composed_present = set(driver["composed_flags"])
        unknown = composed_present - set(cap_flags)
        checker.check(not unknown, f"{where}.composed_flags: unknown CapFlags {sorted(unknown)}")
        union_names = names_for(composed_union[name], cap_flags)
        checker.check(
            composed_present == union_names,
            f"{where}.composed_flags: matrix {sorted(composed_present)} != features.asm union {sorted(union_names)}",
        )
        additions = set(driver.get("composed_flags_aapcs64_additions", []))
        checker.check(
            additions == names_for(aapcs64_only[name], cap_flags),
            f"{where}.composed_flags_aapcs64_additions: matrix {sorted(additions)} "
            f"!= features.asm aapcs64-only {sorted(names_for(aapcs64_only[name], cap_flags))}",
        )
        checker.check(
            set(driver["flags"]) <= composed_present,
            f"{where}.flags: {sorted(set(driver['flags']) - composed_present)} not in composed_flags",
        )

        # 1 + 7. Evidence file must exist.
        checker.require(ROOT / driver["test"], f"{where}.test")

        exec_mode = driver["exec_mode"]
        checker.check(exec_mode in EXEC_MODES, f"{where}.exec_mode: {exec_mode!r} not in {EXEC_MODES}")

        # --- queues
        queues = driver["queues"]
        checker.check(bool(queues), f"{where}.queues: must list at least one queue family")
        seen_kinds: set[str] = set()
        for index, queue in enumerate(queues):
            qwhere = f"{where}.queues[{index}]"
            kind = queue.get("kind")
            checker.check(kind in QUEUE_KINDS, f"{qwhere}.kind: {kind!r} not in {QUEUE_KINDS}")
            if kind in QUEUE_KINDS:
                checker.check(kind not in seen_kinds, f"{qwhere}.kind: duplicate queue family {kind!r}")
                seen_kinds.add(kind)
            checker.check(
                queue.get("exec_mode") in EXEC_MODES,
                f"{qwhere}.exec_mode: {queue.get('exec_mode')!r} not in {EXEC_MODES}",
            )
            checker.check(
                queue.get("exec_mode") == exec_mode,
                f"{qwhere}.exec_mode: {queue.get('exec_mode')!r} contradicts driver exec_mode {exec_mode!r}",
            )
            queue_flags = queue.get("flags", [])
            checker.check(
                set(queue_flags) <= queue_flag_vocab,
                f"{qwhere}.flags: unknown QFLAG_* {sorted(set(queue_flags) - queue_flag_vocab)}",
            )
            commands = queue.get("commands", [])
            checker.check(
                bool(commands),
                f"{qwhere}.commands: must list the core commands the family serves",
            )
            if kind in core_commands:
                checker.check(
                    set(commands) <= set(core_commands[kind]),
                    f"{qwhere}.commands: {sorted(set(commands) - set(core_commands[kind]))} "
                    f"not declared in vocabulary.core_commands.{kind}",
                )
            for op in queue.get("operations", []):
                checker.check(op in operations, f"{qwhere}.operations: unknown operation {op!r}")
                checker.check(
                    op in driver["flags"],
                    f"{qwhere}.operations: {op!r} is not advertised in {where}.flags",
                )
            if not queue.get("operations"):
                checker.check(
                    bool(queue.get("note")),
                    f"{qwhere}: empty operations list needs a note explaining the missing capability flag",
                )

        # --- generations
        generations = driver["generations"]
        checker.check(bool(generations), f"{where}.generations: must list at least one generation")
        seen_ids: set[str] = set()
        for generation in generations:
            gwhere = f"{where}.generations[{generation.get('id', '?')}]"
            missing = [key for key in REQUIRED_GENERATION_KEYS if key not in generation]
            if not checker.check(not missing, f"{gwhere}: missing keys {missing}"):
                continue
            gen_id = generation["id"]
            checker.check(gen_id not in seen_ids, f"{gwhere}: duplicate generation id")
            seen_ids.add(gen_id)

            checker.check(
                generation["isa"] in isa_ids,
                f"{gwhere}.isa: {generation['isa']!r} is not a bt.IsaId member",
            )
            hardware = generation["hardware"]
            checker.check(hardware in HARDWARE, f"{gwhere}.hardware: {hardware!r} not in {HARDWARE}")
            checker.check(bool(generation["encoder"]), f"{gwhere}.encoder: must name the lowering entry point")
            checker.check(bool(generation["driver_mode"]), f"{gwhere}.driver_mode: must describe the mode")
            checker.check(bool(generation["evidence"]), f"{gwhere}.evidence: must state the evidence kind")
            checker.require(ROOT / generation["test"], f"{gwhere}.test")

            sources: list[Path] = []
            for source in generation["lowering_sources"]:
                path = ROOT / source
                checker.require(path, f"{gwhere}.lowering_sources")
                sources.append(path)
            tokens = sh_op_tokens(sources)

            live = generation["last_live_device"]
            checker.check(
                live is None or (isinstance(live, str) and live.strip() != ""),
                f"{gwhere}.last_live_device: must be a non-empty string or null",
            )
            # 5. Unknown and unsupported hardware never claims a live device or enables execution.
            if hardware in ("unknown", "unsupported"):
                checker.check(
                    live is None,
                    f"{gwhere}.last_live_device: {live!r} is claimed although hardware is {hardware!r}",
                )
            if hardware == "verified":
                checker.check(
                    isinstance(live, str) and live.strip() != "",
                    f"{gwhere}.hardware: 'verified' requires a non-null last_live_device",
                )
            if hardware == "unsupported":
                checker.check(bool(generation.get("hardware_note")),
                              f"{gwhere}.hardware_note: unsupported hardware must explain why")
                checker.check(
                    not generation["hydro_lowering"],
                    f"{gwhere}.hydro_lowering: unsupported hardware cannot lower shaders",
                )
            if exec_mode == "model":
                checker.check(
                    not generation["hydro_lowering"],
                    f"{gwhere}.hydro_lowering: a model exec_mode never lowers shaders for execution",
                )

            # 3. Advertised shader ops.
            lowered = generation["hydro_lowering"]
            checker.check(len(lowered) == len(set(lowered)), f"{gwhere}.hydro_lowering: duplicate entries")
            for op in lowered:
                if not checker.check(op in shader_vocab, f"{gwhere}.hydro_lowering: unknown shader op {op!r}"):
                    continue
                required = SHADER_OP_TOKENS.get(op, ())
                checker.check(
                    bool(required) and all(_token_satisfied(token, tokens) for token in required),
                    f"{gwhere}.hydro_lowering: {op!r} needs {list(required)} in {generation['lowering_sources']}",
                )
                gate = SHADER_OP_FLAG.get(op)
                if gate:
                    checker.check(
                        gate in composed_present,
                        f"{gwhere}.hydro_lowering: {op!r} needs features.asm flag {gate!r} on {name}",
                    )
                if op in ("image_store", "image_store_vec4"):
                    checker.check(
                        (name, gen_id) in IMAGE_STORE_TARGETS,
                        f"{gwhere}.hydro_lowering: {op!r} is only lowerable on AMD RDNA2/RDNA3",
                    )

            # 4. Withheld ops must be implemented but unadvertised.
            for entry in generation.get("hydro_lowering_withheld", []):
                wop = entry.get("op") if isinstance(entry, dict) else None
                if not checker.check(
                    wop in shader_vocab,
                    f"{gwhere}.hydro_lowering_withheld: unknown shader op {wop!r}",
                ):
                    continue
                checker.check(
                    isinstance(entry.get("reason"), str) and entry["reason"].strip() != "",
                    f"{gwhere}.hydro_lowering_withheld[{wop}]: needs a reason",
                )
                checker.check(
                    wop not in lowered,
                    f"{gwhere}.hydro_lowering_withheld[{wop}]: also advertised in hydro_lowering",
                )
                required = SHADER_OP_TOKENS.get(wop, ())
                checker.check(
                    bool(required) and all(_token_satisfied(token, tokens) for token in required),
                    f"{gwhere}.hydro_lowering_withheld[{wop}]: backend {generation['lowering_sources']} "
                    f"does not implement {list(required)}",
                )
                gate = SHADER_OP_FLAG.get(wop)
                if gate:
                    checker.check(
                        gate not in composed_present,
                        f"{gwhere}.hydro_lowering_withheld[{wop}]: {gate} is advertised, so the op is not withheld",
                    )

    # --- Ergo work-arounds
    workarounds = matrix["ergo_workarounds"]
    checker.check(bool(workarounds), "ergo_workarounds: must catalog the current work-arounds")
    seen_workaround: set[str] = set()
    for entry in workarounds:
        ident = entry.get("id", "?")
        where = f"ergo_workarounds[{ident}]"
        missing = [key for key in REQUIRED_WORKAROUND_KEYS if key not in entry]
        if not checker.check(not missing, f"{where}: missing keys {missing}"):
            continue
        checker.check(ident not in seen_workaround, f"{where}: duplicate id")
        seen_workaround.add(ident)
        checker.check(entry["layer"] in WORKAROUND_LAYERS,
                      f"{where}.layer: {entry['layer']!r} not in {list(WORKAROUND_LAYERS)}")
        for driver in entry["drivers"]:
            checker.check(driver in drivers, f"{where}.drivers: unknown driver {driver!r}")
        checker.check(bool(entry["core_hook"]), f"{where}.core_hook: must name the hooked symbol")
        checker.check(bool(entry["summary"]), f"{where}.summary: must describe the work-around")
        checker.check(bool(entry["replaced_by"]), f"{where}.replaced_by: must name the retirement step")
        checker.check(bool(entry["evidence"]), f"{where}.evidence: must cite files")
        for path in entry["evidence"]:
            checker.require(ROOT / path, f"{where}.evidence")
        checker.require(ROOT / entry["test"], f"{where}.test")

    return report(checker, quiet)


def report(checker: Checker, quiet: bool) -> int:
    if checker.errors:
        print(f"FAIL: {len(checker.errors)} of {checker.checks} checks failed", file=sys.stderr)
        for error in checker.errors:
            print(f"  - {error}", file=sys.stderr)
        return 1
    if not quiet:
        print(f"OK: {checker.checks} capability-matrix checks passed")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--matrix", default=str(MATRIX), help="capability matrix to verify")
    parser.add_argument("--quiet", action="store_true", help="only print failures")
    args = parser.parse_args()
    return verify(Path(args.matrix), args.quiet)


if __name__ == "__main__":
    sys.exit(main())
