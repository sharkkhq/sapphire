#!/usr/bin/env python3
"""Offline, reproducible sync and equivalence gate for the embedded Unown core.

Commands:
  --check                      Verify the snapshot, its pinned upstream bytes and
                               the embedded EXE1 regions.
  [--from DIR] [--commit REV]  Sync the snapshot from upstream git objects at REV
                               (default: the pinned commit), never the work tree.
                               DIR defaults to $UNOWN_DIR or ~/Sharkk/unown.
  --pin-embedded               Re-pin the embedded L1 region digest after its
                               provenance has been bound to the snapshot sources.

Every check is offline and uses only the Python standard library.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import os
import subprocess
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
L0_MODULES = ("unown/abi/types.asm",)
L1_MODULES = (
	("unown/core/hash", "hsh"),
	("unown/core/bignum", "bn"),
	("unown/core/ast", "ast"),
	("unown/sat/cdcl", "sat"),
	("unown/proof/drat", "drat"),
	("unown/proof/fp_eval", "fpe"),
	("unown/proof/model_check", "mchk"),
	("unown/theory/bv_blast", "bvb"),
	("unown/theory/array", "tarr"),
)
PIN_SUFFIX = " (region contents; nested imports/regions are forbidden in EXE1 includes).\n"
L1_BEGIN = "// Begin pinned Unown L1 modules\n"
L1_END = "// End pinned Unown L1 modules\n"
SNAPSHOT_PREFIX = "third_party/unown/"
IMPORT_RE = re.compile(r'^import "([^"\n]+)"', re.M)


class CheckError(Exception):
	pass


# BLAKE3 (hash mode only), used to bind Hydro @hydro-input provenance offline.
_IV = (0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19)
_PERM = (2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8)
_CHUNK_START, _CHUNK_END, _PARENT, _ROOT = 1, 2, 4, 8
_M32 = 0xFFFFFFFF


def _g(s, a, b, c, d, x, y):
	s[a] = (s[a] + s[b] + x) & _M32
	s[d] ^= s[a]
	s[d] = ((s[d] >> 16) | (s[d] << 16)) & _M32
	s[c] = (s[c] + s[d]) & _M32
	s[b] ^= s[c]
	s[b] = ((s[b] >> 12) | (s[b] << 20)) & _M32
	s[a] = (s[a] + s[b] + y) & _M32
	s[d] ^= s[a]
	s[d] = ((s[d] >> 8) | (s[d] << 24)) & _M32
	s[c] = (s[c] + s[d]) & _M32
	s[b] ^= s[c]
	s[b] = ((s[b] >> 7) | (s[b] << 25)) & _M32


def _compress(cv, block, counter, length, flags):
	m = list(int.from_bytes(block[i:i + 4], "little") for i in range(0, 64, 4))
	s = list(cv) + list(_IV[:4]) + [counter & _M32, (counter >> 32) & _M32, length, flags]
	for r in range(7):
		_g(s, 0, 4, 8, 12, m[0], m[1])
		_g(s, 1, 5, 9, 13, m[2], m[3])
		_g(s, 2, 6, 10, 14, m[4], m[5])
		_g(s, 3, 7, 11, 15, m[6], m[7])
		_g(s, 0, 5, 10, 15, m[8], m[9])
		_g(s, 1, 6, 11, 12, m[10], m[11])
		_g(s, 2, 7, 8, 13, m[12], m[13])
		_g(s, 3, 4, 9, 14, m[14], m[15])
		if r < 6:
			m = [m[i] for i in _PERM]
	return [s[i] ^ s[i + 8] for i in range(8)]


def _chunk_output(chunk, counter):
	cv = _IV
	blocks = [chunk[i:i + 64] for i in range(0, len(chunk), 64)] or [b""]
	for i, block in enumerate(blocks[:-1]):
		cv = _compress(cv, block, counter, 64, _CHUNK_START if i == 0 else 0)
	last = blocks[-1]
	flags = _CHUNK_END | (_CHUNK_START if len(blocks) == 1 else 0)
	return cv, last.ljust(64, b"\0"), counter, len(last), flags


def blake3(data: bytes) -> str:
	chunks = [data[i:i + 1024] for i in range(0, len(data), 1024)] or [b""]
	stack = []
	for index, chunk in enumerate(chunks[:-1]):
		cv = _compress(*_chunk_output(chunk, index))
		total = index + 1
		while total & 1 == 0:
			left = stack.pop()
			cv = _compress(_IV, b"".join(w.to_bytes(4, "little") for w in left + cv), 0, 64, _PARENT)
			total >>= 1
		stack.append(cv)
	cv, block, counter, length, flags = _chunk_output(chunks[-1], len(chunks) - 1)
	while stack:
		child = _compress(cv, block, counter, length, flags)
		cv, block, counter, length, flags = (
			_IV, b"".join(w.to_bytes(4, "little") for w in stack.pop() + child), 0, 64, _PARENT,
		)
	out = _compress(cv, block, counter, length, flags | _ROOT)
	return b"".join(w.to_bytes(4, "little") for w in out).hex()


def sha256(data: bytes) -> str:
	return hashlib.sha256(data).hexdigest()


# Upstream <-> snapshot import normalization. Only `import` lines change.
def normalize(text: str, std_root: Path) -> str:
	def canonical(match):
		path = match[1].removeprefix("build/asm/")
		if path.startswith("unown/"):
			path = SNAPSHOT_PREFIX + path
			if path.removeprefix(SNAPSHOT_PREFIX).removesuffix(".asm") in dict(L1_MODULES):
				path = path.removesuffix(".asm") + ".hydro"
		elif path.startswith("std/") and path.endswith(".asm"):
			hydro = path.removesuffix(".asm") + ".hydro"
			if (std_root / hydro).exists() and not (std_root / path).exists():
				path = hydro
		return f'import "{path}"'
	return IMPORT_RE.sub(canonical, text)


def denormalize(text: str) -> str:
	def upstream(match):
		path = match[1]
		if path.startswith(SNAPSHOT_PREFIX + "unown/"):
			path = path.removeprefix(SNAPSHOT_PREFIX)
			if path.endswith(".hydro"):
				path = "build/asm/" + path.removesuffix(".hydro") + ".asm"
		elif path.startswith("std/") and path.endswith(".hydro"):
			path = path.removesuffix(".hydro") + ".asm"
		return f'import "{path}"'
	return IMPORT_RE.sub(upstream, text)


def snapshot_files():
	return ["LICENSE", *L0_MODULES, *(f"{mod}.hydro" for mod, _ in L1_MODULES)]


def upstream_files():
	return ["LICENSE", *L0_MODULES, *(f"{mod}.hydro" for mod, _ in L1_MODULES)]


def read_pin(snapshot: Path) -> dict:
	try:
		return tomllib.loads((snapshot / "UPSTREAM.toml").read_text())
	except (OSError, tomllib.TOMLDecodeError) as exc:
		raise CheckError(f"UPSTREAM.toml unreadable: {exc}") from exc


def render_pin(commit: str, embedded_sha256: str, embedded_l0_sha256: str, upstream: dict[str, str]) -> str:
	lines = [
		"# Pinned upstream snapshot of Unown's freestanding L1 QF_ABV + Model-Checker core.",
		"# Refresh with: bash tools/sync_unown_snapshot.sh --from /path/to/unown [--commit REV]",
		"# Verify with:  bash tools/sync_unown_snapshot.sh --check",
		"",
		"[upstream]",
		'name = "unown"',
		'license = "MIT"',
		f'commit = "{commit}"',
		f'short_commit = "{commit[:8]}"',
		f'embedded_sha256 = "{embedded_sha256}"',
		f'embedded_l0_sha256 = "{embedded_l0_sha256}"',
		'layer = "L0+L1 freestanding (zero OS syscalls, zero global mutable state)"',
		"",
		"[modules]",
		"l0 = [",
		*(f'\t"{rel}",' for rel in L0_MODULES),
		"]",
		"l1_hydro = [",
		*(f'\t"{mod}.hydro",' for mod, _ in L1_MODULES),
		"]",
		"",
		"# SHA-256 of the exact upstream bytes at `commit`; the snapshot differs only",
		"# by the deterministic import normalization in tools/sync_unown_snapshot.py.",
		"[upstream_sha256]",
		*(f'"{rel}" = "{upstream[rel]}"' for rel in upstream_files()),
		"",
	]
	return "\n".join(lines)


def render_sums(snapshot: Path) -> str:
	return "".join(f"{sha256((snapshot / rel).read_bytes())}  {rel}\n" for rel in snapshot_files())


def flatten_l0(text: str) -> str:
	"""Reproduce the EXE1 flattening of unown/abi/types.asm (module prefix `unown_abi_`)."""
	text = re.sub(r"^module_version .*\n", "", text, flags=re.M)
	names = sorted(set(re.findall(r"^(?:enum|struct) (\w+)", text, re.M)) | set(re.findall(r"^(\w+)\s*=", text, re.M)))
	local = re.compile(r"(?<![.\w])(?:" + "|".join(map(re.escape, names)) + r")\b")
	out = []
	for line in text.splitlines(keepends=True):
		code, sep, comment = line.partition("//")
		line = local.sub(lambda m: "unown_abi_" + m[0], code) + sep + comment
		out.append(re.sub(r"\babi\.([A-Z]\w*)", r"unown_abi_\1", line))
	return "".join(out) + "\n"


def _section(text: str, header: str, end_marker: str) -> str:
	if text.count(header) != 1:
		raise CheckError(f"expected exactly one {header.strip()!r} header")
	start = text.index(header) + len(header)
	end = text.find(end_marker, start)
	if end < 0:
		raise CheckError(f"unterminated section after {header.strip()!r}")
	return text[start:end]


def _provenance(section: str, label: str) -> dict[str, tuple[str, str]]:
	blocks = re.findall(r"^// @hydro-provenance v1\n(.*?)^// @hydro-provenance-end$", section, re.M | re.S)
	if len(blocks) != 1:
		raise CheckError(f"{label}: expected exactly one @hydro-provenance block, found {len(blocks)}")
	inputs = {}
	for kind, path, digest in re.findall(r"^// @hydro-input kind=(\w+) path=(\S+) ver=\S+ blake3=([0-9a-f]{64})$", blocks[0], re.M):
		if path in inputs:
			raise CheckError(f"{label}: duplicate provenance input {path}")
		inputs[path] = (kind, digest)
	return inputs


def _transitive_imports(upstream_bytes: dict[str, bytes], mod: str) -> tuple[set[str], set[str]]:
	"""Hydro records every transitively imported companion and std module as an input."""
	deps: set[str] = set()
	stds: set[str] = set()
	pending = [mod]
	while pending:
		for path in IMPORT_RE.findall(upstream_bytes[f"{pending.pop()}.hydro"].decode()):
			if path.startswith("std/"):
				stds.add(path)
			elif path.startswith("build/asm/unown/"):
				if path not in deps:
					deps.add(path)
					pending.append(path.removeprefix("build/asm/").removesuffix(".asm"))
			elif path != L0_MODULES[0]:
				raise CheckError(f"{mod}: unexpected import {path}")
	return deps, stds


def check(snapshot: Path, solver: Path) -> list[str]:
	pin = read_pin(snapshot)
	up = pin.get("upstream", {})
	commit, short = up.get("commit", ""), up.get("short_commit", "")
	if not re.fullmatch(r"[0-9a-f]{40}", commit) or short != commit[:8]:
		raise CheckError("UPSTREAM.toml: commit must be a 40-hex SHA and short_commit its 8-char prefix")
	modules = pin.get("modules", {})
	if modules.get("l0") != list(L0_MODULES) or modules.get("l1_hydro") != [f"{m}.hydro" for m, _ in L1_MODULES]:
		raise CheckError("UPSTREAM.toml: [modules] differs from the synced module set")
	pinned_upstream = pin.get("upstream_sha256", {})
	if sorted(pinned_upstream) != sorted(upstream_files()):
		raise CheckError("UPSTREAM.toml: [upstream_sha256] must list exactly the synced files")

	# 1. Snapshot bytes match SHA256SUMS, which lists exactly the synced files.
	sums = (snapshot / "SHA256SUMS").read_text()
	if sums != render_sums(snapshot):
		expected = {rel: sha256((snapshot / rel).read_bytes()) for rel in snapshot_files()}
		listed = dict((p, h) for h, p in re.findall(r"^([0-9a-f]{64})  (\S+)$", sums, re.M))
		bad = sorted(rel for rel in set(expected) | set(listed) if expected.get(rel) != listed.get(rel))
		raise CheckError(f"SHA256SUMS mismatch: {bad or 'formatting'}")

	# 2. Snapshot == normalize(pinned upstream bytes): the inverse must hash to the pin
	#    and re-normalize to the identical snapshot bytes.
	upstream_bytes = {}
	for rel in upstream_files():
		text = (snapshot / rel).read_text()
		original = denormalize(text) if rel.endswith(".hydro") else text
		if rel.endswith(".hydro") and normalize(original, ROOT) != text:
			raise CheckError(f"{rel}: snapshot is not in canonical normalized form")
		if sha256(original.encode()) != pinned_upstream[rel]:
			raise CheckError(f"{rel}: snapshot drifted from pinned upstream bytes at {short}")
		upstream_bytes[rel] = original.encode()

	# 3. Embedded identity names the pinned commit exactly once.
	text = solver.read_text()
	identities = re.findall(r'^\s*byte "unown-embedded \(([^)]*)\)", 0$', text, re.M)
	if identities != [short]:
		raise CheckError(f"{solver.name}: expected pinned short_commit {short!r}, found {identities!r}")

	# 4. Embedded L0 region is reproduced byte-for-byte from the snapshot.
	l0_header = f"// Pinned {SNAPSHOT_PREFIX}{L0_MODULES[0]}{PIN_SUFFIX}"
	l0 = _section(text, l0_header, "// Pinned ")
	if l0 != flatten_l0((snapshot / L0_MODULES[0]).read_text()):
		raise CheckError(f"{solver.name}: embedded {L0_MODULES[0]} region differs from flatten(snapshot)")
	if sha256(l0.encode()) != up.get("embedded_l0_sha256"):
		raise CheckError(f"{solver.name}: embedded L0 region digest differs from embedded_l0_sha256")

	# 5. Embedded L1 region: exact pinned module order, one provenance block per module,
	#    hydro inputs bound to the pinned upstream sources and dependency edges bound to imports.
	if text.count(L1_BEGIN) != 1 or text.count(L1_END) != 1 or text.index(L1_BEGIN) >= text.index(L1_END):
		raise CheckError(f"{solver.name}: missing, repeated or misordered Unown L1 boundaries")
	l1 = text[text.index(L1_BEGIN) + len(L1_BEGIN):text.index(L1_END)]
	headers = re.findall(r"^// Pinned (\S+) \(region contents", l1, re.M)
	expected_headers = [f"{SNAPSHOT_PREFIX}{mod}.asm" for mod, _ in L1_MODULES]
	if headers != expected_headers:
		raise CheckError(f"{solver.name}: L1 module sections {headers} != pinned order {expected_headers}")
	parts = re.split(r"^// Pinned \S+ \(region contents.*\n", l1, flags=re.M)[1:]
	types_digest = blake3(upstream_bytes[L0_MODULES[0]])
	companions: dict[str, str] = {}
	std_inputs: dict[str, str] = {}
	for (mod, prefix), part in zip(L1_MODULES, parts, strict=True):
		label = f"embedded {mod}"
		if not part.startswith("// Generated by hydro "):
			raise CheckError(f"{label}: section is not Hydro output")
		inputs = _provenance(part, label)
		source = f"{mod}.hydro"
		name = Path(source).name
		if inputs.pop(name, None) != ("hydro", blake3(upstream_bytes[source])):
			raise CheckError(f"{label}: @hydro-input {name} is not bound to the pinned source")
		if inputs.pop(L0_MODULES[0], None) != ("asm", types_digest):
			raise CheckError(f"{label}: @hydro-input {L0_MODULES[0]} is not bound to the pinned source")
		deps, stds = _transitive_imports(upstream_bytes, mod)
		if set(inputs) != deps | stds:
			raise CheckError(f"{label}: provenance inputs {sorted(inputs)} != source imports {sorted(deps | stds)}")
		for path, (kind, digest) in inputs.items():
			if kind != "asm":
				raise CheckError(f"{label}: unexpected {kind} input {path}")
			seen = (companions if path in deps else std_inputs).setdefault(path, digest)
			if seen != digest:
				raise CheckError(f"{label}: mixed-generation input {path} ({digest[:8]} != {seen[:8]})")
		if not re.search(rf"\bunown_{prefix}_\w", part):
			raise CheckError(f"{label}: no unown_{prefix}_ symbols")
		companions_order = [f"build/asm/{m}.asm" for m, _ in L1_MODULES]
		if any(companions_order.index(d) >= companions_order.index(f"build/asm/{mod}.asm") for d in deps):
			raise CheckError(f"{label}: depends on a module embedded after it")
	if sha256(l1.encode()) != up.get("embedded_sha256"):
		raise CheckError(f"{solver.name}: flattened EXE1 L1 region differs from embedded_sha256")
	return [
		f"snapshot == normalize(upstream {short}) for {len(upstream_bytes)} files",
		f"embedded L0 region reproduced from {L0_MODULES[0]}",
		f"embedded L1 provenance bound for {len(parts)} modules ({len(companions)} companion, {len(std_inputs)} std inputs consistent)",
	]


def pin_embedded(snapshot: Path, solver: Path) -> None:
	pin_path = snapshot / "UPSTREAM.toml"
	previous = pin_path.read_text()
	pin = read_pin(snapshot)
	text = solver.read_text()
	if text.count(L1_BEGIN) != 1 or text.count(L1_END) != 1:
		raise CheckError(f"{solver.name}: missing or repeated Unown L1 boundaries")
	l1 = text[text.index(L1_BEGIN) + len(L1_BEGIN):text.index(L1_END)]
	l0 = _section(text, f"// Pinned {SNAPSHOT_PREFIX}{L0_MODULES[0]}{PIN_SUFFIX}", "// Pinned ")
	pin_path.write_text(render_pin(
		pin["upstream"]["commit"], sha256(l1.encode()), sha256(l0.encode()), pin.get("upstream_sha256", {}),
	))
	# Digests are only accepted once every source-binding check passes.
	try:
		check(snapshot, solver)
	except CheckError:
		pin_path.write_text(previous)
		raise


def _git_show(repo: Path, rev: str, rel: str) -> bytes:
	result = subprocess.run(["git", "-C", str(repo), "show", f"{rev}:{rel}"], capture_output=True)
	if result.returncode != 0:
		raise CheckError(f"upstream {rev[:8]} has no {rel}: {result.stderr.decode().strip()}")
	return result.stdout


def sync(snapshot: Path, upstream: Path, rev: str | None) -> str:
	pin = read_pin(snapshot) if (snapshot / "UPSTREAM.toml").exists() else {}
	rev = rev or pin.get("upstream", {}).get("commit")
	if not rev:
		raise CheckError("no --commit given and no pinned commit in UPSTREAM.toml")
	resolved = subprocess.run(
		["git", "-C", str(upstream), "rev-parse", "--verify", "--quiet", f"{rev}^{{commit}}"],
		capture_output=True, text=True,
	)
	if resolved.returncode != 0:
		raise CheckError(f"{upstream}: cannot resolve upstream commit {rev!r} (offline git objects required)")
	commit = resolved.stdout.strip()
	digests = {}
	for rel in upstream_files():
		data = _git_show(upstream, commit, rel)
		digests[rel] = sha256(data)
		if rel.endswith(".hydro"):
			text = data.decode()
			data = normalize(text, ROOT).encode()
			if denormalize(data.decode()) != text:
				raise CheckError(f"{rel}: upstream imports are not reversibly normalizable")
		destination = snapshot / rel
		destination.parent.mkdir(parents=True, exist_ok=True)
		destination.write_bytes(data)
	(snapshot / "SHA256SUMS").write_text(render_sums(snapshot))
	up = pin.get("upstream", {})
	(snapshot / "UPSTREAM.toml").write_text(
		render_pin(commit, up.get("embedded_sha256", ""), up.get("embedded_l0_sha256", ""), digests)
	)
	return commit


def main(argv=None) -> int:
	parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
	mode = parser.add_mutually_exclusive_group()
	mode.add_argument("--check", action="store_true")
	mode.add_argument("--from", dest="upstream", type=Path, metavar="DIR")
	mode.add_argument("--pin-embedded", action="store_true")
	parser.add_argument("--commit", metavar="REV")
	parser.add_argument("--snapshot", type=Path, default=ROOT / "third_party" / "unown")
	parser.add_argument("--solver", type=Path, default=ROOT / "src" / "compiler" / "verify" / "unown_solver.asm")
	args = parser.parse_args(argv)
	if not (args.check or args.pin_embedded or args.upstream):
		args.upstream = Path(os.environ.get("UNOWN_DIR", Path.home() / "Sharkk" / "unown"))
	try:
		if args.upstream:
			commit = sync(args.snapshot, args.upstream, args.commit)
			print(f"Synced Unown freestanding QF_ABV core snapshot ({commit[:8]}) into {args.snapshot}")
			print("Refresh the embedded regions, then run --pin-embedded and --check.")
			return 0
		if args.pin_embedded:
			pin_embedded(args.snapshot, args.solver)
			print("embedded Unown region digests re-pinned")
			return 0
		for line in check(args.snapshot, args.solver):
			print(f"ok: {line}")
	except CheckError as exc:
		print(f"error: {exc}", file=sys.stderr)
		return 1
	print("unown snapshot checksums, identity and embedded modules OK")
	return 0


if __name__ == "__main__":
	sys.exit(main())
