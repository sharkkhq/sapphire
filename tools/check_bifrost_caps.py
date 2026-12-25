#!/usr/bin/env python3
"""Mechanically verify docs/bifrost-capabilities.json.

Cross-checks the published capability matrix against the machine-readable sources
so a doc claim can never drift from the assembly it describes:

  * std/bifrost/drivers/features.asm   composed per-driver capability flags (per ABI variant)
  * std/bifrost/types.asm              CapFlags / SHADER_OP_* / QFLAG_* / IsaId / ExecMode / DriverOps / Limits
  * std/bifrost/caps.hydro             the Milestone 4 graphics Limits advertised per backend kind
  * std/bifrost/drivers/*.asm          the driver sources that populate DriverOps and read extended passes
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
  8. Milestone 4 graphics Limits (gfx_caps, max_vertex_streams, max_viewports, max_vertex_attribs,
     max_vertex_stride, color_sample_counts, depth_sample_counts) equal the values caps.hydro:limits
     computes for every backend kind, and every GCAP_* name exists in std/bifrost/types.asm.
  9. DriverOps slot count, byte size and offsets equal the struct in std/bifrost/types.asm and its
     layout asserts, and each listed callback is dispatched by Core and populated by exactly the
     drivers whose sources assign the slot.
 10. Every Milestone 4 feature support claim follows its gate: a driver may only advertise native or
     model support when caps.hydro or its pass source provides the gate, native support names a
     verified generation with a live device, and unsupported drivers explain the rejection path.
 11. Milestone 4 open gaps cite existing evidence and are still open: `still_present` tokens remain
     in their file and `absent_in` tokens are still missing from the scoped region.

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
HYDRO = ROOT / "std/bifrost/caps.hydro"

EXEC_MODES = ("native", "host_emulation", "model")
HARDWARE = ("verified", "unknown", "unsupported")
SUPPORT = ("native", "model", "unsupported")
QUEUE_KINDS = ("gfx", "compute")
WORKAROUND_LAYERS = ("core", "core+ergo", "driver", "ergo", "ergo+driver")

# Milestone 4 graphics Limits fields published in the matrix and evaluated from caps.hydro:limits.
GFX_LIMIT_FIELDS = (
    "gfx_caps", "max_vertex_streams", "max_vertex_attribs", "max_vertex_stride", "max_viewports",
    "color_sample_counts", "depth_sample_counts",
)
# Limits fields whose value is a bitmask over legal sample counts instead of a plain count.
SAMPLE_COUNT_FIELDS = ("color_sample_counts", "depth_sample_counts")
SAMPLES = (1, 2, 4, 8)
GFX_GUARD = "if (flags & bt.CAP_GFX) ~= 0 then"
GFX_DRIVERS = ("CPU", "SIM", "AMD", "ADRENO", "INTEL", "NVIDIA", "METAL")

REQUIRED_FEATURE_KEYS = ("plan", "gate", "core", "drivers", "evidence", "test")
GATE_KEYS = ("gfx_cap", "gfx_caps_all", "limit", "at_least", "sample_counts", "driver_source_token")
REQUIRED_GAP_KEYS = ("id", "summary", "evidence", "retires_when")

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


def parse_struct_fields(text: str, name: str) -> list[str]:
    match = re.search(rf"^struct {name}, layout=c\n(.*?)^end", text, re.S | re.M)
    if not match:
        raise ValueError(f"std/bifrost/types.asm: struct {name} not found")
    return [line.split(":")[0].strip() for line in match.group(1).splitlines() if line.strip()]


def parse_asserts(text: str) -> dict[str, int]:
    return {m.group(1): int(m.group(2)) for m in re.finditer(r"^assert ([\w.]+) == (\d+)", text, re.M)}


def parse_named_bits(text: str, prefix: str) -> dict[str, int]:
    return {m.group(1): int(m.group(2)) for m in re.finditer(rf"^({prefix}[A-Z0-9_]+)\s*=\s*(\d+)", text, re.M)}


# ---------------------------------------------------------------- caps.hydro evaluation
#
# The Milestone 4 graphics limits are published by Hydro (std/bifrost/caps.hydro:limits), so the
# checker evaluates that block instead of restating it. Only the constructs that actually appear in
# the gfx block are accepted; anything else is an error so a cap.hydro rewrite cannot drift silently.

HYDRO_TOKEN = re.compile(
    r"\s*(bt\.[A-Za-z0-9_]+|[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)*|\d+|==|~=|>=|<=|[()&|<>+\-])"
)


def hydro_tokens(expr: str) -> list[str]:
    tokens: list[str] = []
    pos = 0
    while pos < len(expr):
        match = HYDRO_TOKEN.match(expr, pos)
        if not match:
            raise ValueError(f"caps.hydro: cannot tokenize {expr[pos:]!r}")
        tokens.append(match.group(1))
        pos = match.end()
    return tokens


class _HydroExpr:
    """Precedence-climbing evaluator for the scalar expressions used by caps.hydro:limits."""

    def __init__(self, expr: str, resolve) -> None:
        self.tokens = hydro_tokens(expr)
        self.pos = 0
        self.resolve = resolve

    def parse(self) -> int:
        if not self.tokens:
            raise ValueError("caps.hydro: empty expression")
        value = self._logical_or()
        if self.pos != len(self.tokens):
            raise ValueError(f"caps.hydro: trailing tokens {self.tokens[self.pos:]}")
        return value

    def _peek(self) -> str | None:
        return self.tokens[self.pos] if self.pos < len(self.tokens) else None

    def _take(self) -> str:
        token = self._peek()
        if token is None:
            raise ValueError("caps.hydro: unexpected end of expression")
        self.pos += 1
        return token

    def _binary(self, operators: tuple[str, ...], operand, combine) -> int:
        value = operand()
        while self._peek() in operators:
            self._take()
            value = combine(value, operand())
        return value

    def _logical_or(self) -> int:
        return self._binary(("or",), self._logical_and, lambda left, right: int(bool(left) or bool(right)))

    def _logical_and(self) -> int:
        return self._binary(("and",), self._compare, lambda left, right: int(bool(left) and bool(right)))

    def _compare(self) -> int:
        value = self._bit_or()
        while self._peek() in ("==", "~=", "<", ">", "<=", ">="):
            operator = self._take()
            right = self._bit_or()
            if operator == "==":
                value = int(value == right)
            elif operator == "~=":
                value = int(value != right)
            elif operator == "<":
                value = int(value < right)
            elif operator == ">":
                value = int(value > right)
            elif operator == "<=":
                value = int(value <= right)
            else:
                value = int(value >= right)
        return value

    def _bit_or(self) -> int:
        return self._binary(("|",), self._bit_and, lambda left, right: left | right)

    def _bit_and(self) -> int:
        return self._binary(("&",), self._unary, lambda left, right: left & right)

    def _unary(self) -> int:
        if self._peek() == "not":
            self._take()
            return int(not self._unary())
        return self._atom()

    def _atom(self) -> int:
        token = self._take()
        if token == "(":
            value = self._logical_or()
            if self._take() != ")":
                raise ValueError("caps.hydro: unbalanced parenthesis")
            return value
        if token.isdigit():
            return int(token)
        return self.resolve(token)


def hydro_block(text: str, guard: str) -> list[str]:
    """Return the statement lines of the `guard ... end` block, nesting-aware."""
    lines = text.splitlines()
    start = next((index for index, raw in enumerate(lines) if raw.strip() == guard), None)
    if start is None:
        raise ValueError(f"caps.hydro: block {guard!r} not found")
    depth = 1
    body: list[str] = []
    for raw in lines[start + 1:]:
        line = raw.split("//")[0].strip()
        if not line:
            continue
        if line.startswith("if ") and line.endswith(" then") and not line.endswith(" end"):
            depth += 1
        elif line == "end":
            depth -= 1
            if depth == 0:
                return body
        body.append(line)
    raise ValueError(f"caps.hydro: unterminated block {guard!r}")


def parse_silicon_profiles(types_text: str, profiles_text: str) -> dict[str, dict[str, int]]:
    """Parse per-backend SiliconProfile scalar fields from std/bifrost/drivers/profiles.asm."""
    gcap = parse_named_bits(types_text, "GCAP_")
    bcap = parse_named_bits(types_text, "BCAP_")
    execs = parse_enums(types_text).get("ExecMode", {})
    sil_text = (ROOT / "std/bifrost/drivers/silicon.asm").read_text()
    sil_bits: dict[str, int] = {"XPORT_NONE": 0}
    for m in re.finditer(r"^((?:SIL|XPORT|PROF_FLG)_[A-Z0-9_]+)\s*=\s*1\s*<<\s*(\d+)", sil_text, re.M):
        sil_bits[m.group(1)] = 1 << int(m.group(2))
    sil_enums = parse_enums(sil_text)
    for ename, emap in sil_enums.items():
        for k, v in emap.items():
            sil_bits[f"{ename}.{k}"] = v
    bt_consts: dict[str, int] = {**gcap, **bcap}
    for ename, emap in parse_enums(types_text).items():
        for k, v in emap.items():
            bt_consts[f"{ename}.{k}"] = v
    for m in re.finditer(r"^(MIP_LAYOUT_[A-Z0-9_]+)\s*=\s*(\d+)", types_text, re.M):
        bt_consts[m.group(1)] = int(m.group(2))
    consts: dict[str, int] = {**bt_consts}
    for m in re.finditer(r"^(_[A-Z0-9_]+)\s*=\s*(.+)$", profiles_text, re.M):
        expr = m.group(2).split("//")[0].strip()
        val = 0
        for part in expr.split("|"):
            tok = part.strip()
            if tok.startswith("bt."):
                tok = tok[3:]
            if tok not in consts:
                raise ValueError(f"profiles.asm: unknown constant {tok!r}")
            val |= consts[tok]
        consts[m.group(1)] = val

    # Load imported architecture profile modules referenced by profiles.asm
    arch_mods: dict[str, dict[str, int]] = {}
    for m in re.finditer(r'^\s*import\s+"(std/bifrost/drivers/[^"]+)"\s+as\s+([A-Za-z0-9_]+)', profiles_text, re.M):
        mod_path, alias = ROOT / m.group(1), m.group(2)
        if alias in ("bt", "hw") or not mod_path.exists():
            continue
        if alias == "cpu_arch" and alias in arch_mods:
            continue
        mod_vals: dict[str, int] = {}
        for cm in re.finditer(r"^([A-Z][A-Z0-9_]*)\s*=\s*(.+)$", mod_path.read_text(), re.M):
            cname, cexpr = cm.group(1), cm.group(2).split("//")[0].strip()
            cval = 0
            for part in cexpr.split("|"):
                tok = part.strip()
                if tok.isdigit():
                    cval |= int(tok)
                elif tok.startswith("hw.") and tok[3:] in sil_bits:
                    cval |= sil_bits[tok[3:]]
                else:
                    raise ValueError(f"{mod_path.name}: unknown token {tok!r} in {cname}")
            mod_vals[cname] = cval
        arch_mods[alias] = mod_vals

    def eval_scalar(expr: str) -> int:
        expr = expr.split("//")[0].strip()
        val = 0
        for part in expr.split("|"):
            tok = part.strip()
            if tok.isdigit():
                val |= int(tok)
            elif tok.startswith("bt.EXEC_"):
                val |= execs[tok[len("bt.EXEC_"):]]
            elif tok.startswith("bt.") and tok[3:] in bt_consts:
                val |= bt_consts[tok[3:]]
            elif tok.startswith("hw.") and tok[3:] in sil_bits:
                val |= sil_bits[tok[3:]]
            elif "." in tok:
                mod_name, attr = tok.split(".", 1)
                if mod_name in arch_mods and attr in arch_mods[mod_name]:
                    val |= arch_mods[mod_name][attr]
                else:
                    raise ValueError(f"profiles.asm: unresolved symbol {tok!r}")
            elif tok in consts:
                val |= consts[tok]
            else:
                raise ValueError(f"profiles.asm: unresolved token {tok!r}")
        return val

    profiles: dict[str, dict[str, int]] = {}
    cur_backend: str | None = None
    last_t0 = 0
    for raw in profiles_text.splitlines():
        line = raw.split("//")[0].strip()
        m_be = re.match(r"^(?:if|elseif)\s+kind:32\s*==\s*bt\.BackendKind\.([A-Z0-9_]+)\s+then$", line)
        if m_be:
            cur_backend = m_be.group(1)
            profiles.setdefault(cur_backend, {
                "exec_mode": 0, "gfx_state_caps": 0, "max_vertex_attribs": 0,
                "max_viewports": 0, "color_sample_counts": 0, "depth_sample_counts": 0,
                "wired_exec": 0, "wired_tex": 0,
            })
            last_t0 = 0
            continue
        if line.startswith("elseif kind:32 >=") or line == ".done:":
            if line == ".done:" and cur_backend is not None:
                break
            cur_backend = None
            continue
        if line == "else":
            continue
        if cur_backend is None:
            continue
        m_t0 = re.match(r"^(?:t0\s*=\s*|movi\s+@t0,\s*)(.+)$", line)
        if m_t0:
            last_t0 = eval_scalar(m_t0.group(1))
            continue
        m_st = re.match(r"^mem(?:32|64)\[out\s*\+\s*hw\.SiliconProfile\.([a-z0-9_]+)\]\s*=\s*t0(?::32)?$", line)
        if m_st:
            profiles[cur_backend][m_st.group(1)] = last_t0
    return profiles


def _hydro_resolver(env: dict[str, int], gcap: dict[str, int], cap_flags: dict[str, int],
                    backends: dict[str, int], execs: dict[str, int], sil_bits: dict[str, int]):
    def resolve(name: str) -> int:
        if name in env:
            return env[name]
        if name == "true":
            return 1
        if name == "false":
            return 0
        if name.startswith("hw.") and name[3:] in sil_bits:
            return sil_bits[name[3:]]
        if name.startswith("bt.") and name[3:].startswith("CAP_"):
            key = name[3:][len("CAP_"):]
            if key in cap_flags:
                return cap_flags[key]
        if name.startswith("bt.") and name[3:].startswith("GCAP_"):
            if name[3:] in gcap:
                return gcap[name[3:]]
        if name.startswith("bt.") and name[3:].startswith("BACKEND_"):
            key = name[3:][len("BACKEND_"):]
            if key in backends:
                return backends[key]
        if name.startswith("bt.") and name[3:].startswith("EXEC_"):
            key = name[3:][len("EXEC_"):]
            if key in execs:
                return execs[key]
        raise ValueError(f"caps.hydro: unknown name {name!r}")
    return resolve


def eval_gfx_block(body: list[str], env: dict[str, int], resolve, limit_fields: list[str],
                   gfx_fields: tuple[str, ...]) -> dict[str, int]:
    values = {field: 0 for field in gfx_fields}
    frames: list[list[bool]] = []
    active = True

    def assign(statement: str) -> None:
        match = re.match(r"^out\.([A-Za-z0-9_]+)\s*=\s*(.+)$", statement)
        if not match:
            raise ValueError(f"caps.hydro: unsupported statement {statement!r}")
        field, expr = match.group(1), match.group(2)
        if field not in limit_fields:
            raise ValueError(f"caps.hydro: out.{field} is not a bt.Limits field")
        if field in values:
            values[field] = _HydroExpr(expr, resolve).parse()

    for line in body:
        if line.startswith("if "):
            head, sep, tail = line[3:].partition(" then")
            if not sep:
                raise ValueError(f"caps.hydro: unsupported if statement {line!r}")
            tail = tail.strip()
            cond = bool(_HydroExpr(head, resolve).parse())
            if tail.endswith(" end"):
                if active and cond:
                    assign(tail[:-len(" end")].strip())
                continue
            frames.append([active, cond])
            active = active and cond
        elif line.startswith("elseif "):
            if not frames:
                raise ValueError("caps.hydro: elseif outside if")
            head, sep, tail = line[len("elseif "):].partition(" then")
            tail = tail.strip()
            if not sep or tail:
                raise ValueError(f"caps.hydro: unsupported elseif statement {line!r}")
            parent_active, taken = frames[-1]
            cond = not taken and bool(_HydroExpr(head, resolve).parse())
            frames[-1][1] = taken or cond
            active = parent_active and cond
        elif line == "else":
            if not frames:
                raise ValueError("caps.hydro: else outside if")
            parent_active, taken = frames[-1]
            frames[-1][1] = True
            active = parent_active and not taken
        elif line == "end":
            if not frames:
                raise ValueError("caps.hydro: end outside if")
            active = frames.pop()[0]
        elif line.startswith(("while ", "for ", "match ")):
            raise ValueError(f"caps.hydro: unsupported control flow {line!r} in the gfx block")
        elif active:
            assign(line)
    if frames:
        raise ValueError("caps.hydro: unterminated if inside the gfx block")
    return values


def hydro_gfx_limits(types_text: str, hydro_text: str, cap_flags: dict[str, int]) -> dict[str, dict[str, int]]:
    """Evaluate the graphics Limits caps.hydro publishes for every backend kind."""
    enums = parse_enums(types_text)
    backends = enums.get("BackendKind", {})
    execs = enums.get("ExecMode", {})
    gcap = parse_named_bits(types_text, "GCAP_")
    limit_fields = parse_struct_fields(types_text, "Limits")
    sil_text = (ROOT / "std/bifrost/drivers/silicon.asm").read_text()
    sil_bits = {m.group(1): 1 << int(m.group(2)) for m in re.finditer(r"^(SIL_[A-Z0-9_]+)\s*=\s*1\s*<<\s*(\d+)", sil_text, re.M)}
    profiles = parse_silicon_profiles(types_text, (ROOT / "std/bifrost/drivers/profiles.asm").read_text())
    body = hydro_block(hydro_text, GFX_GUARD)
    result: dict[str, dict[str, int]] = {}
    for name in GFX_DRIVERS:
        if name not in backends:
            raise ValueError(f"std/bifrost/types.asm: BackendKind.{name} not found")
        prof = profiles.get(name, {})
        exec_mode = prof.get("exec_mode", execs["NATIVE"])
        env = {"kind": backends[name], "flags": cap_flags["GFX"], "out.exec_mode": exec_mode}
        for k, v in prof.items():
            env[f"prof.{k}"] = v
        result[name] = eval_gfx_block(
            body, env, _hydro_resolver(env, gcap, cap_flags, backends, execs, sil_bits), limit_fields, GFX_LIMIT_FIELDS,
        )
    return result


def symbol_declared(path: Path, symbol: str) -> bool:
    text = path.read_text()
    if path.suffix == ".hydro":
        return re.search(rf"^(?:export )?function {re.escape(symbol)}\b", text, re.M) is not None
    return re.search(rf"^\s*(?:alias\s+)?{re.escape(symbol)}\b", text, re.M) is not None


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

    verify_milestone4(checker, matrix, types_text, cap_flags)
    # Architectural gate: Core Hydro modules must query SiliconProfile, never switch on vendor BackendKind.
    vendor_re = re.compile(r"\bBACKEND_(?:AMD|CPU|SIM|ADRENO|INTEL|NVIDIA|METAL|MALI|VIDEOCORE)\b")
    for rel in ("std/bifrost/caps.hydro", "std/bifrost/views.hydro", "std/bifrost/program_bindings.hydro"):
        text = (ROOT / rel).read_text()
        hits = vendor_re.findall(text)
        checker.check(not hits, f"silicon_bridge.{rel}: forbidden vendor BackendKind switch(es): {sorted(set(hits))}")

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


def _gate_satisfied(checker: Checker, gate: dict, where: str, driver: str,
                    limits: dict[str, int], gcap: dict[str, int]) -> bool:
    """True when caps.hydro (or the driver source) advertises the feature gate for one driver."""
    unknown = set(gate) - set(GATE_KEYS)
    if not checker.check(not unknown, f"{where}.gate: unknown keys {sorted(unknown)}"):
        return False
    if not checker.check(bool(gate), f"{where}.gate: must state at least one condition"):
        return False
    satisfied = True
    bits = limits["gfx_caps"]
    required: list[str] = []
    if "gfx_cap" in gate:
        required.append(gate["gfx_cap"])
    required.extend(gate.get("gfx_caps_all", []))
    for name in required:
        if not checker.check(name in gcap, f"{where}.gate: unknown GCAP bit {name!r}"):
            return False
        satisfied = satisfied and (bits & gcap[name]) == gcap[name]
    if "limit" in gate:
        field = gate["limit"]
        if not checker.check(field in GFX_LIMIT_FIELDS and field not in SAMPLE_COUNT_FIELDS and field != "gfx_caps",
                             f"{where}.gate.limit: {field!r} must be a scalar Milestone 4 Limits field"):
            return False
        at_least = gate.get("at_least", 1)
        if not checker.check(isinstance(at_least, int) and at_least >= 1,
                             f"{where}.gate.at_least: must be a positive count, got {at_least!r}"):
            return False
        satisfied = satisfied and limits[field] >= at_least
    if "sample_counts" in gate:
        spec = gate["sample_counts"]
        field = spec.get("field") if isinstance(spec, dict) else None
        if not checker.check(field in SAMPLE_COUNT_FIELDS,
                             f"{where}.gate.sample_counts.field: {field!r} must be one of {list(SAMPLE_COUNT_FIELDS)}"):
            return False
        mask = 0
        for value in spec.get("values", []):
            if not checker.check(value in SAMPLES,
                                 f"{where}.gate.sample_counts.values: {value!r} not one of {list(SAMPLES)}"):
                return False
            mask |= value
        satisfied = satisfied and (limits[field] & mask) == mask
    if "driver_source_token" in gate:
        token = gate["driver_source_token"]
        source = ROOT / f"std/bifrost/drivers/{driver.lower()}.asm"
        text = source.read_text() if source.is_file() else ""
        satisfied = satisfied and token in text
    return satisfied


def verify_milestone4(checker: Checker, matrix: dict, types_text: str, cap_flags: dict[str, int]) -> None:
    section = matrix.get("milestone4")
    if not checker.check(isinstance(section, dict), "milestone4: matrix has no structured Milestone 4 section"):
        return
    required = ("plan", "limits", "driver_ops", "features", "open_gaps")
    missing = [key for key in required if key not in section]
    if not checker.check(not missing, f"milestone4: missing keys {missing}"):
        return

    drivers: dict[str, dict] = matrix["drivers"]
    checker.check(
        set(matrix["vocabulary"].get("support", {})) == set(SUPPORT),
        f"vocabulary.support: {sorted(matrix['vocabulary'].get('support', {}))} != {sorted(SUPPORT)}",
    )
    checker.check(bool(section["plan"]), "milestone4.plan: must name the plan step it implements")

    gcap = parse_named_bits(types_text, "GCAP_")
    checker.check(len(gcap) > 0, "std/bifrost/types.asm: GCAP_* graphics capability bits not found")
    limit_fields = parse_struct_fields(types_text, "Limits")

    # 8. Published graphics limits must equal what caps.hydro:limits computes per backend kind.
    limits = section["limits"]
    checker.check(limits.get("source") == "std/bifrost/caps.hydro",
                  f"milestone4.limits.source: {limits.get('source')!r} must be std/bifrost/caps.hydro")
    checker.require(HYDRO, "milestone4.limits.source")
    checker.check(set(limits.get("fields", [])) == set(GFX_LIMIT_FIELDS),
                  f"milestone4.limits.fields: {sorted(limits.get('fields', []))} != {sorted(GFX_LIMIT_FIELDS)}")
    for field in limits.get("fields", []):
        checker.check(field in limit_fields, f"milestone4.limits.fields: {field!r} is not a bt.Limits field")
    expected: dict[str, dict[str, int]] = {}
    try:
        expected = hydro_gfx_limits(types_text, HYDRO.read_text(), cap_flags)
    except (KeyError, ValueError) as error:
        checker.check(False, f"milestone4.limits: {error}")

    published = limits.get("drivers", {})
    checker.check(set(published) == set(expected),
                  f"milestone4.limits.drivers: {sorted(published)} != {sorted(expected)}")
    for name, actual in expected.items():
        where = f"milestone4.limits.drivers.{name}"
        entry = published.get(name)
        if not isinstance(entry, dict):
            continue
        checker.check(set(entry) == set(GFX_LIMIT_FIELDS),
                      f"{where}: keys {sorted(entry)} != {sorted(GFX_LIMIT_FIELDS)}")
        declared_caps = set(entry.get("gfx_caps", []))
        unknown_caps = declared_caps - set(gcap)
        checker.check(not unknown_caps, f"{where}.gfx_caps: unknown GCAP bits {sorted(unknown_caps)}")
        expected_caps = {token for token, bit in gcap.items() if actual["gfx_caps"] & bit == bit}
        checker.check(declared_caps == expected_caps,
                      f"{where}.gfx_caps: matrix {sorted(declared_caps)} != caps.hydro {sorted(expected_caps)}")
        for field in GFX_LIMIT_FIELDS:
            if field == "gfx_caps":
                continue
            value = entry.get(field)
            if field in SAMPLE_COUNT_FIELDS:
                ok = (isinstance(value, list) and all(v in SAMPLES for v in value)
                      and value == sorted(set(value)))
                checker.check(ok, f"{where}.{field}: must be the sorted sample counts, got {value!r}")
                mask = 0
                for sample in value if isinstance(value, list) else []:
                    if sample in SAMPLES:
                        mask |= sample
                checker.check(mask == actual[field],
                              f"{where}.{field}: matrix mask {mask} != caps.hydro {actual[field]}")
            else:
                checker.check(value == actual[field],
                              f"{where}.{field}: matrix {value!r} != caps.hydro {actual[field]!r}")

    # 9. DriverOps gains must match the struct, its layout asserts and the driver sources.
    ops = section["driver_ops"]
    ops_asserts = parse_asserts(types_text)
    checker.check(ops.get("struct") == "bt.DriverOps", f"milestone4.driver_ops.struct: {ops.get('struct')!r} != 'bt.DriverOps'")
    checker.check(bool(ops.get("source")), "milestone4.driver_ops.source: must name the struct's source file")
    checker.require(ROOT / ops.get("source", ""), "milestone4.driver_ops.source")
    try:
        ops_fields = parse_struct_fields(types_text, "DriverOps")
    except ValueError as error:
        ops_fields = []
        checker.check(False, f"milestone4.driver_ops: {error}")
    checker.check(ops.get("slots") == len(ops_fields),
                  f"milestone4.driver_ops.slots: {ops.get('slots')!r} != {len(ops_fields)} struct fields")
    checker.check(ops.get("bytes") == ops_asserts.get("DriverOps.SIZE"),
                  f"milestone4.driver_ops.bytes: {ops.get('bytes')!r} != assert DriverOps.SIZE {ops_asserts.get('DriverOps.SIZE')!r}")
    added = ops.get("added", [])
    checker.check(bool(added), "milestone4.driver_ops.added: must list the Milestone 4 callbacks")
    for entry in added:
        name = entry.get("name", "?")
        where = f"milestone4.driver_ops.added[{name}]"
        if not checker.check(name in ops_fields, f"{where}: {name!r} is not a bt.DriverOps field"):
            continue
        slot = ops_fields.index(name)
        checker.check(entry.get("slot") == slot, f"{where}.slot: {entry.get('slot')!r} != struct index {slot}")
        checker.check(entry.get("offset") == slot * 8, f"{where}.offset: {entry.get('offset')!r} != {slot * 8}")
        checker.check(ops_asserts.get(f"DriverOps.{name}") == entry.get("offset"),
                      f"{where}.offset: {entry.get('offset')!r} != assert DriverOps.{name} == "
                      f"{ops_asserts.get(f'DriverOps.{name}')!r}")
        checker.check(bool(entry.get("signature")), f"{where}.signature: must state the callback signature")
        core_path_text, _, core_symbol = str(entry.get("core", "")).partition(":")
        core_path = ROOT / core_path_text
        if checker.require(core_path, f"{where}.core"):
            core_text = core_path.read_text()
            checker.check(
                re.search(rf"^\s*{re.escape(core_symbol)}:", core_text, re.M) is not None,
                f"{where}.core: {core_path_text} has no {core_symbol!r} entry point",
            )
            checker.check(
                f"bt.DriverOps.{name}" in core_text,
                f"{where}.core: {core_path_text} never dispatches through bt.DriverOps.{name}",
            )
        implementers = set()
        for driver in GFX_DRIVERS:
            source = ROOT / f"std/bifrost/drivers/{driver.lower()}.asm"
            if source.is_file() and f"bt.DriverOps.{name}" in source.read_text():
                implementers.add(driver)
        declared_impl = set(entry.get("implemented_by", []))
        checker.check(declared_impl == implementers,
                      f"{where}.implemented_by: matrix {sorted(declared_impl)} != driver sources {sorted(implementers)}")
        checker.check(bool(entry.get("note")), f"{where}.note: must explain the drivers that leave the slot zero")

    # 10. Feature support claims must follow the advertised gate.
    features = section["features"]
    checker.check(bool(features), "milestone4.features: must list the Milestone 4 capabilities")
    for name, feature in features.items():
        where = f"milestone4.features[{name}]"
        missing = [key for key in REQUIRED_FEATURE_KEYS if key not in feature]
        if not checker.check(not missing, f"{where}: missing keys {missing}"):
            continue
        checker.check(bool(feature["plan"]), f"{where}.plan: must quote the plan bullet it implements")
        checker.check(bool(feature["core"]), f"{where}.core: must name the Core entry points")
        for symbol in feature["core"]:
            path_text, _, symbol_name = symbol.partition(":")
            path = ROOT / path_text
            if checker.require(path, f"{where}.core"):
                checker.check(symbol_declared(path, symbol_name),
                              f"{where}.core: {path_text} does not declare {symbol_name!r}")
        gate = feature["gate"]
        if not checker.check(isinstance(gate, dict), f"{where}.gate: must be a gate object"):
            continue
        declared = feature["drivers"]
        checker.check(set(declared) == set(expected),
                      f"{where}.drivers: {sorted(declared)} != {sorted(expected)}")
        for driver, limits_values in expected.items():
            dwhere = f"{where}.drivers[{driver}]"
            entry = declared.get(driver)
            if not isinstance(entry, dict):
                continue
            support = entry.get("support")
            if not checker.check(support in SUPPORT, f"{dwhere}.support: {support!r} not in {list(SUPPORT)}"):
                continue
            satisfied = _gate_satisfied(checker, gate, where, driver, limits_values, gcap)
            if not satisfied:
                checker.check(
                    support == "unsupported",
                    f"{dwhere}.support: {support!r} claims a capability that caps.hydro does not advertise",
                )
            else:
                exec_mode = drivers.get(driver, {}).get("exec_mode")
                implied = "model" if exec_mode == "model" else "native"
                checker.check(support == implied,
                              f"{dwhere}.support: {support!r} != {implied!r} implied by exec_mode {exec_mode!r}")
            checker.check(bool(entry.get("note")), f"{dwhere}.note: must explain the implementation or rejection")
            if support not in ("native", "model"):
                continue
            generation = entry.get("generation")
            if not checker.check(isinstance(generation, str) and generation != "",
                                 f"{dwhere}.generation: {support!r} support must name its generation"):
                continue
            generations = {
                item["id"]: item for item in drivers.get(driver, {}).get("generations", [])
                if isinstance(item, dict) and isinstance(item.get("id"), str)
            }
            if not checker.check(generation in generations,
                                 f"{dwhere}.generation: {generation!r} not in drivers.{driver}.generations"):
                continue
            if support == "native":
                checker.check(generations[generation].get("hardware") == "verified",
                              f"{dwhere}.generation: {support!r} support needs hardware 'verified', got "
                              f"{generations[generation].get('hardware')!r}")
                checker.check(bool(generations[generation].get("last_live_device")),
                              f"{dwhere}.generation: {support!r} support needs a live device")
            else:
                checker.check(drivers.get(driver, {}).get("exec_mode") == "model",
                              f"{dwhere}.support: 'model' requires driver exec_mode 'model'")
        for path in feature["evidence"]:
            checker.require(ROOT / path, f"{where}.evidence")
        checker.require(ROOT / feature["test"], f"{where}.test")

    # 11. Open gaps must still be open; a closed gap fails so the matrix is retired with the fix.
    gaps = section["open_gaps"]
    seen_gaps: set[str] = set()
    for entry in gaps:
        ident = entry.get("id", "?")
        where = f"milestone4.open_gaps[{ident}]"
        missing = [key for key in REQUIRED_GAP_KEYS if key not in entry]
        if not checker.check(not missing, f"{where}: missing keys {missing}"):
            continue
        checker.check(ident not in seen_gaps, f"{where}: duplicate id")
        seen_gaps.add(ident)
        checker.check(bool(entry["summary"]), f"{where}.summary: must describe the gap")
        checker.check(bool(entry["retires_when"]), f"{where}.retires_when: must state what closes the gap")
        for path in entry["evidence"]:
            checker.require(ROOT / path, f"{where}.evidence")
        still = entry.get("still_present")
        if isinstance(still, dict):
            path = ROOT / still.get("file", "")
            if checker.require(path, f"{where}.still_present"):
                text = _scoped_text(checker, where, "still_present", path, still)
                checker.check(bool(still.get("tokens")), f"{where}.still_present: must list tokens")
                for token in still.get("tokens", []):
                    checker.check(token in text,
                                  f"{where}.still_present: {token!r} is gone from {still['file']}; retire this gap")
        absent = entry.get("absent_in")
        if isinstance(absent, dict):
            path = ROOT / absent.get("file", "")
            if checker.require(path, f"{where}.absent_in"):
                text = _scoped_text(checker, where, "absent_in", path, absent)
                checker.check(bool(absent.get("tokens")), f"{where}.absent_in: must list tokens")
                for token in absent.get("tokens", []):
                    checker.check(token not in text,
                                  f"{where}.absent_in: {token!r} now appears in {absent['file']}; retire this gap")


def _scoped_text(checker: Checker, where: str, key: str, path: Path, spec: dict) -> str:
    """File text, narrowed to the region starting at `scope` when one is named."""
    text = path.read_text()
    scope = spec.get("scope")
    if not scope:
        return text
    if not checker.check(scope in text, f"{where}.{key}: scope marker {scope!r} not in {rel(path)}"):
        return ""
    return text[text.index(scope):]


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
