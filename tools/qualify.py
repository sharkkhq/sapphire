#!/usr/bin/env python3
"""Offline Sapphire release qualification (WISHLIST 9.1).

One entry point reproduces the required evidence for a candidate revision and
writes one machine-readable report. It fails closed: a missing result, an
unverified fixture, an unproven offline sandbox or a diagnostic option keeps
the report unqualified, not only a nonzero exit.

    python3 tools/qualify_fixtures.py stage        # online, once per fixture set
    python3 tools/qualify.py --output qualification.json

Steps run in a fresh clone of the candidate with an empty HOME, empty caches,
no network (Linux user+network namespace, macOS sandbox-exec), and external
Hydro or solver executables shadowed on PATH. See docs/qualification.md.
"""

from __future__ import annotations

import argparse
import ctypes
import hashlib
import importlib.util
import json
import os
import platform
import shlex
import shutil
import socket
import struct
import subprocess
import sys
import time
import traceback
from pathlib import Path
from typing import Callable, Dict, List, Optional, Sequence

ROOT = Path(__file__).resolve().parent.parent
SCHEMA = "sapphire-qualification/1"
TARGETS = ("sysv_x64", "aapcs64", "darwin_a64")
BUILD_FLAGS = ("--no-cache", "--no-legacy-hydro-text")
DEFAULT_FIXTURES = ROOT / ".cache" / "qualify" / "fixtures"

# Every qualifying run must record each of these as passed. Fixture builds for
# required fixtures are added from the candidate's manifest.
REQUIRED_STEPS = (
    "source",
    "isolation",
    "host",
    "fixtures",
    "seeds",
    "bootstrap-host",
    "bootstrap-targets",
    "bootstrap-independent",
    "check-hydro-sources",
    "m8-offline",
    "check",
    "check-full",
    "corpus",
    "tracked-files",
)
SUITE_TIERS = (("check", "check.json"), ("full", "full.json"))

# Host variables that select tools, caches or jobs are dropped; the run sets
# its own. SAPPHIRE_TEST_WINE is an explicit opt-in for Win32 loader coverage.
SCRUB_PREFIXES = ("SAPPHIRE", "HYDRO", "DEFOGGER", "UNOWN", "PROVE_", "XDG_")
SCRUB_NAMES = {"KY", "CHECK_JOBS", "HOST_ABI", "OLD", "IDENTITY_ARGS", "MAKEFLAGS", "MFLAGS", "MAKELEVEL",
               "MAKEOVERRIDES", "TMPDIR", "HOME", "PYTHONPATH", "PYTHONHOME", "PYTHONSTARTUP"}
PASS_THROUGH = {"SAPPHIRE_TEST_WINE"}
# Installed copies must never stand in for the candidate's in-tree Hydro or
# the pinned independent solver.
SHADOWED = ("hydro", "unown", "z3", "cvc5", "bitwuzla", "yices-smt2", "boolector")
TOOLS = ("git", "make", "bash", "python3", "clang", "llvm-objdump", "gcc", "qemu-aarch64", "qemu-x86_64",
         "qemu-system-x86_64", "qemu-system-aarch64", "wine", "offscreen", "rr", "sha256sum", "shasum",
         "unshare", "sandbox-exec")
DARWIN_PROFILE = (
    "(version 1)(allow default)"
    '(deny network-outbound (remote ip "*:*"))(allow network-outbound (remote ip "localhost:*"))'
    '(deny network-bind (local ip "*:*"))(allow network-bind (local ip "localhost:*"))'
)


class StepFailed(Exception):
    pass


class Unavailable(Exception):
    pass


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def host_abi() -> str:
    system, machine = platform.system(), platform.machine().lower()
    if system == "Darwin" and machine in ("arm64", "aarch64"):
        return "darwin_a64"
    if system == "Linux" and machine == "x86_64":
        return "sysv_x64"
    if system == "Linux" and machine in ("aarch64", "arm64"):
        return "aapcs64"
    raise SystemExit(f"error: unsupported qualification host {system}-{machine}")


def now() -> str:
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


def tree_digest(source: Path, paths: Sequence[str]) -> str:
    """SHA-256 over tracked content, independent of Git's object hashes."""
    h = hashlib.sha256()
    for rel in sorted(paths):
        p = source / rel
        if p.is_symlink():
            kind, body = "l", hashlib.sha256(os.readlink(p).encode()).hexdigest()
        elif p.is_file():
            kind, body = ("x" if os.access(p, os.X_OK) else "-"), sha256_file(p)
        else:
            kind, body = "?", "absent"
        h.update(f"{kind} {body} {rel}\n".encode())
    return h.hexdigest()


# --------------------------------------------------------------------------
# Network isolation


def _enter_linux_netns() -> None:
    """Move this process into a private user+network namespace with only lo."""
    libc = ctypes.CDLL(None, use_errno=True)
    uid, gid = os.getuid(), os.getgid()
    if libc.unshare(0x10000000 | 0x40000000) != 0:  # CLONE_NEWUSER | CLONE_NEWNET
        e = ctypes.get_errno()
        raise Unavailable(f"unshare(CLONE_NEWUSER|CLONE_NEWNET) failed: {os.strerror(e)}")
    # Map the caller to itself so children run unprivileged with no capabilities.
    Path("/proc/self/setgroups").write_text("deny")
    Path("/proc/self/uid_map").write_text(f"{uid} {uid} 1")
    Path("/proc/self/gid_map").write_text(f"{gid} {gid} 1")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        import fcntl

        ifr = struct.pack("16sH14x", b"lo", 0)
        flags = struct.unpack("16sH14x", fcntl.ioctl(s, 0x8913, ifr))[1]  # SIOCGIFFLAGS
        fcntl.ioctl(s, 0x8914, struct.pack("16sH14x", b"lo", flags | 1))  # SIOCSIFFLAGS IFF_UP


_PROBE = r"""
import errno, json, os, socket, sys
out = {"uid": os.getuid()}
try:
    out["interfaces"] = sorted(l.split(":")[0].strip() for l in open("/proc/self/net/dev").read().splitlines()[2:])
except OSError:
    out["interfaces"] = None
try:
    for line in open("/proc/self/status"):
        if line.startswith("CapEff:"):
            out["cap_eff"] = line.split()[1]
except OSError:
    pass
def attempt(family, addr):
    try:
        s = socket.socket(family, socket.SOCK_STREAM)
    except OSError as e:
        return errno.errorcode.get(e.errno, str(e.errno))
    s.settimeout(3)
    try:
        s.connect(addr)
        return "connected"
    except OSError as e:
        return errno.errorcode.get(e.errno, str(e.errno)) if e.errno else type(e).__name__
    finally:
        s.close()
out["external_ipv4"] = attempt(socket.AF_INET, ("192.0.2.1", 9))
out["external_ipv6"] = attempt(socket.AF_INET6, ("2001:db8::1", 9)) if socket.has_ipv6 else "no-ipv6"
srv = socket.socket()
srv.bind(("127.0.0.1", 0)); srv.listen(1)
c = socket.create_connection(srv.getsockname(), timeout=3)
a, _ = srv.accept(); c.sendall(b"ok"); out["loopback"] = a.recv(2).decode() == "ok"
json.dump(out, sys.stdout)
"""


def probe_offline(wrapper: Sequence[str], env: Dict[str, str]) -> dict:
    p = subprocess.run([*wrapper, sys.executable, "-c", _PROBE], stdout=subprocess.PIPE,
                       stderr=subprocess.PIPE, text=True, env=env, timeout=60)
    if p.returncode != 0:
        raise StepFailed(f"offline probe failed: {p.stderr.strip()[-400:]}")
    ev = json.loads(p.stdout)
    reachable = [k for k in ("external_ipv4", "external_ipv6") if ev[k] == "connected"]
    if reachable:
        raise StepFailed(f"network reachable from sandbox: {reachable}")
    # A timeout means packets left the host; only a local refusal proves isolation.
    blocked = {"ENETUNREACH", "EHOSTUNREACH", "EPERM", "EACCES", "EADDRNOTAVAIL", "EAFNOSUPPORT", "no-ipv6"}
    if ev["external_ipv4"] not in blocked or ev["external_ipv6"] not in blocked:
        raise StepFailed(f"external connect was not refused locally: {ev}")
    if ev["interfaces"] is not None and ev["interfaces"] != ["lo"]:
        raise StepFailed(f"unexpected interfaces in sandbox: {ev['interfaces']}")
    if not ev["loopback"]:
        raise StepFailed("loopback unavailable in sandbox")
    if ev.get("cap_eff") not in (None, "0000000000000000"):
        raise StepFailed(f"sandboxed child kept capabilities {ev['cap_eff']}")
    return ev


# --------------------------------------------------------------------------
# Qualification


def validate_corpus(data: dict) -> None:
    import qualify_corpus as corpus

    expected = {(abi, name, phase) for abi in corpus.TARGETS for name in ('exact', *corpus.EXITS)
                for phase in ('cold', 'warm', 'rebuild')}
    for row in data.get('results', []):
        key = row['target'], Path(row['source']).stem, row['phase']
        if key not in expected or row.get('ok') is not True or not row.get('sha256'):
            raise StepFailed(f'invalid or duplicate corpus result: {key}')
        expected.remove(key)
    if expected:
        raise StepFailed(f'missing corpus results: {sorted(expected)}')


class Qualifier:
    def __init__(self, args: argparse.Namespace):
        self.args = args
        self.abi = host_abi()
        self.commit: Optional[str] = None
        self.work = args.work.resolve()
        self.source = self.work / "source"
        self.logs = self.work / "logs"
        self.reports = self.work / "reports"
        self.stages = self.work / "stages"
        self.wrapper: List[str] = []
        self.extra_env: Dict[str, str] = {}
        self.steps: List[dict] = []
        self.failures: List[str] = []
        self.missing: List[str] = []
        self.diagnostic: List[str] = []
        self.artifacts: Dict[str, dict] = {}
        self.fixtures_mod = None
        self.manifest: Optional[dict] = None
        self.fixture_results: List[dict] = []
        self.capabilities: Dict[str, dict] = {}
        self.registry: Optional[dict] = None
        self.report: dict = {"schema": SCHEMA, "qualified": False, "started": now(),
                             "invocation": [sys.executable, *sys.argv]}
        if args.no_isolation:
            self.diagnostic.append("--no-isolation")
        if args.steps:
            self.diagnostic.append("--steps " + ",".join(args.steps))

    # ---- helpers

    def env(self) -> Dict[str, str]:
        env = {k: v for k, v in os.environ.items()
               if k in PASS_THROUGH or not (k in SCRUB_NAMES or k.startswith(SCRUB_PREFIXES))}
        env.update(
            HOME=str(self.work / "home"),
            TMPDIR=str(self.work / "tmp"),
            XDG_CACHE_HOME=str(self.work / "xdg" / "cache"),
            XDG_CONFIG_HOME=str(self.work / "xdg" / "config"),
            XDG_DATA_HOME=str(self.work / "xdg" / "data"),
            XDG_STATE_HOME=str(self.work / "xdg" / "state"),
            PATH=f"{self.work / 'bin'}{os.pathsep}{os.environ.get('PATH', '/usr/bin:/bin')}",
            PYTHONDONTWRITEBYTECODE="1",
        )
        if self.args.jobs:
            env["CHECK_JOBS"] = str(self.args.jobs)
        env.update(self.extra_env)
        return env

    def run(self, rec: dict, argv: Sequence[str], cwd: Optional[Path] = None, env: Optional[dict] = None,
            check: bool = True) -> int:
        argv = [str(a) for a in argv]
        cwd = cwd or self.source
        log = self.logs / f"{rec['id'].replace(':', '_')}.log"
        log.parent.mkdir(parents=True, exist_ok=True)
        t0 = time.monotonic()
        with log.open("ab") as f:
            f.write(f"$ (cd {cwd} && {shlex.join(argv)})\n".encode())
            f.flush()
            p = subprocess.run([*self.wrapper, *argv], cwd=cwd, env=env or self.env(), stdout=f,
                               stderr=subprocess.STDOUT)
            f.write(f"[exit {p.returncode}]\n".encode())
        rec["commands"].append({"argv": argv, "cwd": str(cwd), "rc": p.returncode,
                                "duration_s": round(time.monotonic() - t0, 3)})
        rec["log"] = str(log)
        if check and p.returncode != 0:
            raise StepFailed(f"{shlex.join(argv)} exited {p.returncode} (log {log})")
        return p.returncode

    def capture(self, argv: Sequence[str], cwd: Optional[Path] = None) -> str:
        p = subprocess.run(list(argv), cwd=cwd or self.source, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           text=True, check=False)
        if p.returncode != 0:
            raise StepFailed(f"{shlex.join(argv)} failed: {p.stderr.strip()[-400:]}")
        return p.stdout.strip()

    def artifact(self, name: str, path: Path) -> str:
        if not path.is_file():
            raise StepFailed(f"missing artifact {name}: {path}")
        digest = sha256_file(path)
        self.artifacts[name] = {"path": str(path), "sha256": digest, "size": path.stat().st_size}
        return digest

    def outcome(self, sid: str) -> Optional[str]:
        for rec in self.steps:
            if rec["id"] == sid:
                return rec["outcome"]
        return None

    def step(self, sid: str, title: str, fn: Callable[[dict], None], required: bool = True,
             needs: Sequence[str] = ()) -> dict:
        rec = {"id": sid, "title": title, "required": required, "needs": list(needs), "commands": [],
               "started": now()}
        self.steps.append(rec)
        blocked = [n for n in needs if self.outcome(n) != "pass"]
        if self.args.steps and sid not in self.args.steps and sid != "source":
            rec.update(outcome="not-run", detail="excluded by --steps")
            return rec
        if blocked:
            rec.update(outcome="blocked", detail="prerequisite did not pass: " + ", ".join(blocked))
            return rec
        print(f"=== qualify: {sid} — {title}", flush=True)
        t0 = time.monotonic()
        try:
            fn(rec)
            rec.setdefault("outcome", "pass")
        except Unavailable as e:
            rec.update(outcome="unavailable", detail=str(e))
        except StepFailed as e:
            rec.update(outcome="fail", detail=str(e))
        except Exception as e:  # noqa: BLE001 - every crash is a recorded failure
            rec.update(outcome="fail", detail=f"{type(e).__name__}: {e}", traceback=traceback.format_exc())
        rec["duration_s"] = round(time.monotonic() - t0, 3)
        print(f"    {rec['outcome'].upper()} ({rec['duration_s']:.1f}s){' — ' + rec['detail'] if rec.get('detail') else ''}",
              flush=True)
        return rec

    # ---- steps

    def s_source(self, rec: dict) -> None:
        if self.work.exists() and any(self.work.iterdir()):
            raise StepFailed(f"work directory {self.work} is not empty")
        for parent in [self.work, *self.work.parents]:
            if (parent / "sapphire.toml").exists() or parent == ROOT:
                raise StepFailed(f"work directory is inside Sapphire project {parent}; imports could escape the candidate")
        commit = self.capture(["git", "-C", str(ROOT), "rev-parse", "--verify", f"{self.args.commit}^{{commit}}"], ROOT)
        self.commit = commit
        dirty = self.capture(["git", "-C", str(ROOT), "status", "--porcelain", "--untracked-files=no"], ROOT)
        for d in ("home", "tmp", "bin", "xdg/cache", "xdg/config", "xdg/data", "xdg/state"):
            (self.work / d).mkdir(parents=True, exist_ok=True)
        self.run(rec, ["git", "clone", "--quiet", "--no-checkout", str(ROOT), str(self.source)], cwd=self.work)
        self.run(rec, ["git", "-c", "advice.detachedHead=false", "checkout", "--quiet", "--detach", commit])
        leftovers = self.capture(["git", "status", "--porcelain", "--ignored"])
        if leftovers:
            raise StepFailed(f"fresh checkout is not clean: {leftovers[:400]}")
        files = self.capture(["git", "ls-files", "-z"]).split("\0")
        files = [f for f in files if f]
        self.tracked = files
        digest = tree_digest(self.source, files)
        mine = sha256_file(Path(__file__).resolve())
        theirs = self.source / "tools" / "qualify.py"
        candidate = sha256_file(theirs) if theirs.is_file() else None
        rec["source"] = {
            "repository": str(ROOT),
            "requested": self.args.commit,
            "commit": commit,
            "tree": self.capture(["git", "rev-parse", f"{commit}^{{tree}}"]),
            "commit_time": self.capture(["git", "show", "-s", "--format=%cI", commit]),
            "tracked_files": len(files),
            "content_sha256": digest,
            "developer_tree_dirty": bool(dirty),
            "checkout": str(self.source),
            "orchestrator_sha256": mine,
            "candidate_orchestrator_sha256": candidate,
        }
        self.report["source"] = rec["source"]
        if mine != candidate:
            self.failures.append("orchestrator: tools/qualify.py differs from the candidate's copy")
        spec = importlib.util.spec_from_file_location("candidate_qualify_fixtures",
                                                      self.source / "tools" / "qualify_fixtures.py")
        if spec is None or not (self.source / "tools" / "qualify_fixtures.py").is_file():
            raise StepFailed("candidate lacks tools/qualify_fixtures.py")
        self.fixtures_mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(self.fixtures_mod)
        self.manifest = self.fixtures_mod.load_manifest(self.source / "tools" / "qualify_fixtures.json")
        # Stubs make any hidden use of an installed Hydro or solver fail loudly.
        for name in SHADOWED:
            stub = self.work / "bin" / name
            stub.write_text(f"#!/bin/sh\necho 'qualify: installed {name} is not a qualification input' >&2\nexit 127\n")
            stub.chmod(0o755)

    def s_isolation(self, rec: dict) -> None:
        if self.args.no_isolation:
            rec.update(outcome="skipped", detail="--no-isolation (diagnostic; report cannot qualify)")
            return
        system = platform.system()
        if system == "Linux":
            _enter_linux_netns()
            rec["mechanism"] = "linux user+network namespace (lo only)"
        elif system == "Darwin":
            if not shutil.which("sandbox-exec"):
                raise StepFailed("sandbox-exec unavailable")
            self.wrapper = ["sandbox-exec", "-p", DARWIN_PROFILE]
            rec["mechanism"] = "sandbox-exec deny non-loopback network"
        else:
            raise StepFailed(f"no offline sandbox for {system}")
        rec["evidence"] = probe_offline(self.wrapper, self.env())

    def s_host(self, rec: dict) -> None:
        env = self.env()
        host = {
            "os": platform.system(),
            "release": platform.release(),
            "version": platform.version(),
            "machine": platform.machine(),
            "abi": self.abi,
            "cpus": os.cpu_count(),
            "python": sys.version.split()[0],
        }
        try:
            for line in Path("/proc/cpuinfo").read_text().splitlines():
                if line.startswith("model name"):
                    host["cpu"] = line.split(":", 1)[1].strip()
                    break
            for line in Path("/proc/meminfo").read_text().splitlines():
                if line.startswith("MemTotal:"):
                    host["mem_kib"] = int(line.split()[1])
        except OSError:
            pass
        if host["os"] == "Darwin":
            host["cpu"] = self.capture(["sysctl", "-n", "machdep.cpu.brand_string"], self.work)
        self.report["host"] = host
        tools = {}
        real_path = os.environ.get("PATH", "")
        for name in TOOLS:
            path = shutil.which(name, path=real_path)
            entry: Dict[str, Optional[str]] = {"path": path}
            if path and name not in ("sandbox-exec", "unshare", "offscreen"):
                try:
                    p = subprocess.run([path, "--version"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                       text=True, timeout=10, env=env, stdin=subprocess.DEVNULL)
                    entry["version"] = (p.stdout.strip().splitlines() or [""])[0][:200]
                except (OSError, subprocess.TimeoutExpired) as e:
                    entry["version"] = f"unknown ({type(e).__name__})"
            tools[name] = entry
        self.report["tools"] = tools
        self.report["environment"] = {
            "home": env["HOME"],
            "tmpdir": env["TMPDIR"],
            "path": env["PATH"],
            "passed_through": sorted(k for k in env if k not in ("HOME", "TMPDIR", "PATH") and not k.startswith("XDG_")),
            "shadowed_executables": {n: shutil.which(n, path=real_path) for n in SHADOWED},
            "check_jobs": env.get("CHECK_JOBS"),
        }
        self.capabilities = self.probe_capabilities(tools)
        rec["capabilities"] = self.capabilities

    def probe_capabilities(self, tools: dict) -> Dict[str, dict]:
        caps: Dict[str, dict] = {}

        def put(name: str, ok: bool, why: str) -> None:
            caps[name] = {"available": ok, "detail": why}

        put("amd-kfd", os.access("/dev/kfd", os.R_OK | os.W_OK), "/dev/kfd read/write")
        renders = sorted(str(p) for p in Path("/dev/dri").glob("renderD*")) if Path("/dev/dri").is_dir() else []
        put("drm-render", any(os.access(p, os.R_OK | os.W_OK) for p in renders), ", ".join(renders) or "no /dev/dri/renderD*")
        put("offscreen-compositor", bool(tools["offscreen"]["path"]), "offscreen on PATH")
        sys_qemu = [n for n in ("qemu-system-x86_64", "qemu-system-aarch64") if tools[n]["path"]]
        put("qemu-system", len(sys_qemu) == 2, ", ".join(sys_qemu) or "no qemu-system-*")
        if self.abi == "sysv_x64":
            put("qemu-user-aarch64", bool(tools["qemu-aarch64"]["path"]), "qemu-aarch64 on PATH")
        else:
            put("qemu-user-aarch64", True, f"native {self.abi}")
        m32 = False
        if tools["gcc"]["path"] and self.abi == "sysv_x64":
            exe = self.work / "tmp" / "m32-probe"
            p = subprocess.run(["gcc", "-m32", "-x", "c", "-", "-o", str(exe)], input="int main(void){return 0;}",
                               text=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=self.env())
            m32 = p.returncode == 0 and subprocess.run([str(exe)]).returncode == 0
        put("i386-runtime", m32, "gcc -m32 compiles and runs")
        wine = bool(tools["wine"]["path"])
        put("wine-pe32", wine and os.environ.get("SAPPHIRE_TEST_WINE") == "1",
            "wine present; set SAPPHIRE_TEST_WINE=1 to opt in" if wine else "wine not installed")
        put("darwin-a64-exec", self.abi == "darwin_a64", "requires a macOS arm64 host")
        return caps

    def s_fixtures(self, rec: dict) -> None:
        store = self.args.fixtures.resolve()
        if not store.is_dir():
            raise StepFailed(f"fixture store {store} absent; run python3 tools/qualify_fixtures.py stage before going offline")
        self.fixture_results = self.fixtures_mod.verify(self.manifest, store)
        rec["store"] = str(store)
        rec["results"] = self.fixture_results
        bad = self.fixtures_mod.blocking(self.fixture_results)
        if bad:
            raise StepFailed("required fixtures unavailable: " + ", ".join(f"{r['id']} ({r['status']})" for r in bad))

    def s_seeds(self, rec: dict) -> None:
        sums = self.source / "bootstrap" / "SHA256SUMS"
        expected = {f"sapphire-{t}" for t in TARGETS}
        listed: Dict[str, str] = {}
        for line in sums.read_text().splitlines():
            if not line.strip():
                continue
            digest, name = line.split()
            listed[name.lstrip("*")] = digest
        if set(listed) != expected:
            raise StepFailed(f"SHA256SUMS lists {sorted(listed)}, expected {sorted(expected)}")
        if (self.source / "bootstrap" / "sapphire").exists():
            raise StepFailed("bootstrap/sapphire exists before the seed is materialized")
        seeds = {}
        for name, pinned in sorted(listed.items()):
            actual = sha256_file(self.source / "bootstrap" / name)
            seeds[name] = {"pinned": pinned, "sha256": actual, "match": actual == pinned}
        self.report["seeds"] = {"sha256sums": sha256_file(sums), "files": seeds}
        rec["seeds"] = seeds
        bad = [n for n, s in seeds.items() if not s["match"]]
        if bad:
            raise StepFailed(f"seed digest mismatch: {bad}")

    def s_bootstrap_host(self, rec: dict) -> None:
        self.run(rec, ["make", "sapphire"])
        seed = self.artifact("bootstrap/sapphire", self.source / "bootstrap" / "sapphire")
        if seed != self.report["seeds"]["files"][f"sapphire-{self.abi}"]["pinned"]:
            raise StepFailed("materialized bootstrap/sapphire differs from the pinned host seed")
        self.artifact("sapphire", self.source / "sapphire")

    def build(self, rec: dict, compiler: Sequence[str], target: str, out: Path, check: bool = True) -> int:
        sign = ["--sign-macho"] if target == "darwin_a64" else []
        rc = self.run(rec, [*compiler, "build", *BUILD_FLAGS, "--target", target, *sign, "src/sapphire.asm",
                            "-o", out], check=check)
        if rc == 0:
            out.chmod(0o755)
        return rc

    def s_bootstrap_targets(self, rec: dict) -> None:
        self.stages.mkdir(parents=True, exist_ok=True)
        seed = self.source / "bootstrap" / f"sapphire-{self.abi}"
        # Mach-O signatures embed the output basename, so every stage uses the
        # golden seed's name in its own directory.
        stage = {n: {t: self.stages / n / f"sapphire-{t}" for t in TARGETS} for n in ("s1", "s2", "s3")}
        for paths in stage.values():
            next(iter(paths.values())).parent.mkdir(parents=True, exist_ok=True)
        for t in TARGETS:
            self.build(rec, [seed], t, stage["s1"][t])
        for prev, nxt in (("s1", "s2"), ("s2", "s3")):
            compiler = stage[prev][self.abi]
            compiler.chmod(0o755)
            for t in TARGETS:
                self.build(rec, [compiler], t, stage[nxt][t])
        targets = {}
        for t in TARGETS:
            digests = {n: self.artifact(f"stage/{n}-{t}", stage[n][t]) for n in ("s1", "s2", "s3")}
            targets[t] = {
                **digests,
                "fixed_point": digests["s1"] == digests["s2"] == digests["s3"],
                "execution": "native" if t == self.abi else "cross-built",
                "built_by": f"bootstrap/sapphire-{self.abi}",
                "matches_golden": digests["s1"] == self.report["seeds"]["files"][f"sapphire-{t}"]["sha256"],
            }
        rec["targets"] = targets
        self.report.setdefault("bootstrap", {})["targets"] = targets
        bad = [t for t, v in targets.items() if not v["fixed_point"]]
        if bad:
            raise StepFailed(f"Stage-1 != Stage-2 != Stage-3 for {bad}")
        # make signs darwin_a64 as "sapphire"; bootstrap-independent compares that name.
        if self.abi != "darwin_a64" and targets[self.abi]["s1"] != self.artifacts["sapphire"]["sha256"]:
            raise StepFailed("make sapphire output differs from the Stage-1 host compiler")

    def s_bootstrap_emulated(self, rec: dict) -> None:
        other = {"sysv_x64": ("aapcs64", "qemu-aarch64"), "aapcs64": ("sysv_x64", "qemu-x86_64")}.get(self.abi)
        unavailable = [] if self.abi == "darwin_a64" else ["darwin_a64 seed execution (requires a macOS arm64 host)"]
        rec["unavailable"] = unavailable
        if other is None:
            raise Unavailable("no user-mode emulator path from a darwin_a64 host")
        abi, emu = other
        if not shutil.which(emu, path=os.environ.get("PATH", "")):
            rec["unavailable"].append(f"{abi} seed execution ({emu} not installed)")
            raise Unavailable(f"{emu} not installed")
        golden = self.source / "bootstrap" / f"sapphire-{abi}"
        s1 = self.stages / "s1" / f"sapphire-{abi}"
        out = {}
        (self.stages / "emu-seed").mkdir(parents=True, exist_ok=True)
        (self.stages / "emu-s2").mkdir(parents=True, exist_ok=True)
        for t in TARGETS:
            path = self.stages / "emu-seed" / f"sapphire-{t}"
            self.build(rec, [emu, golden], t, path)
            out[f"seed:{t}"] = sha256_file(path) == sha256_file(self.stages / "s1" / f"sapphire-{t}")
        path = self.stages / "emu-s2" / f"sapphire-{abi}"
        self.build(rec, [emu, s1], abi, path)
        out[f"fixed_point:{abi}"] = sha256_file(path) == sha256_file(s1)
        rec["agreement"] = out
        rec["execution"] = f"emulated ({emu})"
        self.report.setdefault("bootstrap", {})["emulated"] = {"abi": abi, "emulator": emu, "agreement": out}
        bad = [k for k, ok in out.items() if not ok]
        if bad:
            raise StepFailed(f"emulated {abi} outputs disagree with the {self.abi} seed: {bad}")

    def s_bootstrap_independent(self, rec: dict) -> None:
        self.run(rec, ["make", "sapphire-noverify"])
        self.artifact("sapphire-noverify", self.source / "sapphire-noverify")
        one, two = self.stages / "independent-1" / "sapphire", self.stages / "independent-2" / "sapphire"
        one.parent.mkdir(parents=True, exist_ok=True)
        two.parent.mkdir(parents=True, exist_ok=True)
        self.build(rec, [self.source / "sapphire-noverify"], self.abi, one)
        one.chmod(0o755)
        self.build(rec, [one], self.abi, two)
        a = self.artifact("stage/independent-1", one)
        b = self.artifact("stage/independent-2", two)
        full = self.artifacts["sapphire"]["sha256"]
        rec["independent"] = {"noverify_to_full": a, "full_self": b, "matches_make_sapphire": a == b == full}
        self.report.setdefault("bootstrap", {})["independent"] = rec["independent"]
        if not a == b == full:
            raise StepFailed("compiler rebuilt through sapphire-noverify differs from make sapphire")

    def s_fixture_build(self, fx: dict) -> Callable[[dict], None]:
        def fn(rec: dict) -> None:
            dest = self.work / "fixtures" / fx["id"]
            self.fixtures_mod.materialize(fx, self.args.fixtures.resolve(), dest)
            subst = {"fixture": str(dest), "source": str(self.source)}
            for argv in fx["build"]["commands"]:
                self.run(rec, [a.format(**subst) for a in argv])
            artifact = dest / fx["build"]["artifact"]
            self.artifact(f"fixture/{fx['id']}", artifact)
            if not os.access(artifact, os.X_OK):
                raise StepFailed(f"{artifact} is not executable")
            if fx["build"].get("env"):
                self.extra_env[fx["build"]["env"]] = str(artifact)
            if fx["id"] == "unown-solver":
                stub = self.work / "bin" / "unown"
                stub.unlink()
                stub.symlink_to(artifact)
        return fn

    def s_make(self, target: str) -> Callable[[dict], None]:
        def fn(rec: dict) -> None:
            self.run(rec, ["make", target])
        return fn

    def s_suites(self, tier: str, target: str, report_name: str) -> Callable[[dict], None]:
        def fn(rec: dict) -> None:
            self.reports.mkdir(parents=True, exist_ok=True)
            path = self.reports / report_name
            env = self.env()
            env["SAPPHIRE_SUITE_REPORT"] = str(path)
            if self.args.suite_timeout:
                env["SAPPHIRE_SUITE_TIMEOUT"] = str(self.args.suite_timeout)
                rec["suite_timeout_seconds"] = self.args.suite_timeout
            rc = self.run(rec, ["make", target], env=env, check=False)
            rec["report"] = str(path)
            if path.is_file():
                self.artifact(f"report/{tier}", path)
            if rc != 0:
                raise StepFailed(f"make {target} exited {rc}")
        return fn

    def s_m8_offline(self, rec: dict) -> None:
        self.run(rec, ["bash", "tests/test_milestone8_offline.sh"])

    def s_corpus(self, rec: dict) -> None:
        script = self.source / "tools" / "qualify_corpus.py"
        if not script.is_file():
            raise StepFailed("candidate lacks tools/qualify_corpus.py (six-ABI corpus evidence missing)")
        self.reports.mkdir(parents=True, exist_ok=True)
        out = self.reports / "corpus.json"
        rc = self.run(rec, [sys.executable, "tools/qualify_corpus.py", "--output", out], check=False)
        if not out.is_file():
            raise StepFailed(f"qualify_corpus.py exited {rc} without writing {out}")
        self.artifact("report/corpus", out)
        try:
            data = json.loads(out.read_text())
        except ValueError as e:
            raise StepFailed(f"corpus report is not JSON: {e}") from e
        if not isinstance(data, dict):
            raise StepFailed("corpus report is not a JSON object")
        verdicts = {k: data[k] for k in ("ok", "qualified", "passed") if k in data and isinstance(data[k], bool)}
        rec["verdicts"] = verdicts
        self.report["corpus"] = {"report": str(out), "sha256": self.artifacts["report/corpus"]["sha256"], **verdicts}
        if rc != 0:
            raise StepFailed(f"qualify_corpus.py exited {rc}")
        if verdicts.get('ok') is not True or not all(verdicts.values()):
            raise StepFailed(f"corpus report verdict {verdicts}")
        if data.get('compiler_sha256') != self.artifacts['sapphire']['sha256']:
            raise StepFailed('corpus compiler does not match bootstrap')
        validate_corpus(data)

    def s_tracked(self, rec: dict) -> None:
        changed = self.capture(["git", "status", "--porcelain", "--untracked-files=no"])
        if changed:
            raise StepFailed(f"qualification modified tracked files: {changed[:400]}")
        digest = tree_digest(self.source, self.tracked)
        if digest != self.report["source"]["content_sha256"]:
            raise StepFailed("tracked content digest changed during qualification")
        rec["content_sha256"] = digest

    # ---- evaluation

    def load_registry(self) -> None:
        defogger = self.source / "defogger"
        p = subprocess.run([sys.executable, "tools/run_suites.py", "--list", "--json", "--defogger", str(defogger)],
                           cwd=self.source, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                           env=self.env())
        if p.returncode != 0:
            raise StepFailed(f"run_suites.py --list --json failed: {p.stderr.strip()[-400:]}")
        self.registry = json.loads(p.stdout)

    def evaluate(self) -> None:
        recorded = {r["id"]: r for r in self.steps}
        required = list(REQUIRED_STEPS)
        for fx in (self.manifest or {}).get("fixtures", []):
            if fx.get("build") and fx.get("required"):
                required.append(f"fixture-build:{fx['id']}")
        for sid in required:
            rec = recorded.get(sid)
            if rec is None:
                self.missing.append(f"step {sid}: not recorded")
            elif rec["outcome"] != "pass" and rec["outcome"] != "fail":
                self.missing.append(f"step {sid}: {rec['outcome']}")
        for rec in self.steps:
            if rec["outcome"] == "fail":
                self.failures.append(f"step {rec['id']}: {rec.get('detail', 'failed')}")
        for opt in self.diagnostic:
            self.failures.append(f"diagnostic option {opt} used; report cannot qualify")

        suites: Dict[str, dict] = {}
        results: Dict[str, Dict[str, dict]] = {}
        if self.source.is_dir() and (self.source / "tools" / "run_suites.py").is_file():
            try:
                self.load_registry()
            except Exception as e:  # noqa: BLE001
                self.missing.append(f"suite registry: {e}")
        reg_tiers = (self.registry or {}).get("tiers", {})
        for tier, name in SUITE_TIERS:
            expected = [s["name"] for s in reg_tiers.get(tier, [])]
            path = self.reports / name
            summary: Dict[str, object] = {"report": str(path), "expected": len(expected)}
            suites[tier] = summary
            if not expected:
                self.missing.append(f"suite registry for tier {tier}")
                continue
            if not path.is_file():
                self.missing.append(f"suite report {tier}: absent")
                continue
            try:
                data = json.loads(path.read_text())
            except ValueError as e:
                self.missing.append(f"suite report {tier}: unreadable ({e})")
                continue
            if data.get("schema") != "sapphire-suite-report/1" or data.get("tier") != tier or data.get("ci_group"):
                self.missing.append(f"suite report {tier}: wrong schema, tier or group")
                continue
            rows = {r["name"]: r for r in data.get("results", [])}
            if len(rows) != len(data['results']):
                self.failures.append(f'suite report {tier}: duplicate result')
            results[tier] = rows
            absent = [n for n in expected if n not in rows or rows[n].get("outcome") == "missing"]
            extra = sorted(set(rows) - set(expected))
            failed = [n for n in expected if n not in absent and
                      (rows[n].get('outcome') != 'pass' or rows[n].get('rc') != 0)]
            summary.update(complete=bool(data.get("complete")), passed=data.get("passed"), failed=failed,
                           missing=absent, unexpected=extra, sha256=sha256_file(path))
            if data.get("complete") is not True:
                self.missing.append(f"suite report {tier}: run incomplete")
            for n in absent:
                self.missing.append(f"suite {tier}/{n}: no result")
            for n in failed:
                self.failures.append(f"suite {tier}/{n}: rc={rows[n].get('rc')}")
            if extra:
                self.failures.append(f"suite report {tier}: unregistered suites {extra}")
        self.report["suites"] = suites

        milestones = {}
        for m, names in sorted((self.registry or {}).get("milestones", {}).items(), key=lambda kv: int(kv[0])):
            rows = []
            for n in names:
                tiers = [t for t, _ in SUITE_TIERS if any(s["name"] == n for s in reg_tiers.get(t, []))]
                if not tiers:
                    self.missing.append(f"milestone {m}: {n} is not registered in a qualification tier")
                    rows.append({"suite": n, "outcome": "unregistered"})
                    continue
                outcomes = {t: results.get(t, {}).get(n, {}).get("outcome", "missing") for t in tiers}
                rows.append({"suite": n, "outcomes": outcomes})
            ok = all(r.get("outcomes") and all(o == "pass" for o in r["outcomes"].values()) for r in rows)
            milestones[m] = {"pass": ok, "suites": rows}
        if set(milestones) != {str(i) for i in range(1, 9)}:
            self.missing.append('expected exit criteria for milestones 1-8')
        for number, result in milestones.items():
            if not result['suites']:
                self.missing.append(f'milestone {number}: no suites')
        self.report["milestones"] = milestones
        self.report["coverage"] = self.coverage(reg_tiers, results)

    def coverage(self, reg_tiers: dict, results: Dict[str, Dict[str, dict]]) -> dict:
        affected: Dict[str, set] = {}
        for rows in reg_tiers.values():
            for s in rows:
                for cap in s.get("capabilities", []):
                    affected.setdefault(cap, set()).add(s["name"])
        unavailable = []
        for cap, info in sorted(self.capabilities.items()):
            if not info["available"]:
                unavailable.append({"kind": "capability", "name": cap, "detail": info["detail"],
                                    "suites": sorted(affected.get(cap, ()))})
        for fx in self.fixture_results:
            if fx["status"] != "ok" and not fx["required"]:
                unavailable.append({"kind": "fixture", "name": fx["id"], "detail": f"{fx['status']}: {fx.get('detail', '')}",
                                    "suites": fx.get("suites", [])})
        for rec in self.steps:
            for item in rec.get("unavailable", []):
                unavailable.append({"kind": "bootstrap", "name": rec["id"], "detail": item, "suites": []})
            if not rec["required"] and rec["outcome"] == "unavailable":
                unavailable.append({"kind": "step", "name": rec["id"], "detail": rec.get("detail", ""), "suites": []})
        skips = {}
        for tier, rows in results.items():
            for name, row in rows.items():
                if row.get("skips"):
                    skips[f"{tier}/{name}"] = row["skips"]
        return {"capabilities": self.capabilities, "unavailable": unavailable, "skips": skips,
                "note": "Coverage is independent of the required suite outcomes."}

    # ---- driver

    def plan(self) -> None:
        self.step("source", "clean checkout of the candidate with empty caches", self.s_source)
        self.step("isolation", "enter and prove the offline sandbox", self.s_isolation, needs=("source",))
        if self.outcome('isolation') != 'pass' and not self.args.no_isolation:
            return
        self.step("host", "record host, tools and capabilities", self.s_host, needs=("source",))
        self.step("fixtures", "verify staged external fixtures offline", self.s_fixtures, needs=("source",))
        self.step("seeds", "verify bootstrap/SHA256SUMS", self.s_seeds, needs=("source",))
        self.step("bootstrap-host", "make sapphire: Stage-0 -> Stage-1 == Stage-2", self.s_bootstrap_host,
                  needs=("seeds",))
        self.step("bootstrap-targets", "Stage-1 == Stage-2 == Stage-3 for sysv_x64, aapcs64, darwin_a64",
                  self.s_bootstrap_targets, needs=("bootstrap-host",))
        self.step("bootstrap-emulated", "emulated cross-host seed agreement", self.s_bootstrap_emulated,
                  required=False, needs=("bootstrap-host",))
        self.step("bootstrap-independent", "rebuild the full compiler with make sapphire-noverify's output",
                  self.s_bootstrap_independent, needs=("bootstrap-host",))
        for fx in (self.manifest or {}).get("fixtures", []):
            if fx.get("build"):
                self.step(f"fixture-build:{fx['id']}", f"build pinned fixture {fx['id']} offline",
                          self.s_fixture_build(fx), required=bool(fx.get("required")),
                          needs=("fixtures", "bootstrap-host"))
        self.step("check-hydro-sources", "make check-hydro-sources", self.s_make("check-hydro-sources"),
                  needs=("source",))
        self.step("m8-offline", "bash tests/test_milestone8_offline.sh", self.s_m8_offline, needs=("source",))
        self.step("check", "make check", self.s_suites("check", "check", "check.json"), needs=("bootstrap-host",))
        self.step("check-full", "make check-full", self.s_suites("full", "check-full", "full.json"),
                  needs=("bootstrap-host",))
        self.step("corpus", "python3 tools/qualify_corpus.py (six-ABI corpus)", self.s_corpus,
                  needs=("bootstrap-host",))
        self.step("tracked-files", "tracked sources unchanged after qualification", self.s_tracked,
                  needs=("source",))

    def execute(self) -> int:
        try:
            self.plan()
        finally:
            try:
                self.evaluate()
            except Exception as e:  # noqa: BLE001
                self.missing.append(f"evaluation crashed: {type(e).__name__}: {e}")
            self.report.update(
                finished=now(),
                target={"host_abi": self.abi, "targets": list(TARGETS)},
                work=str(self.work),
                fixtures=self.fixture_results,
                steps=self.steps,
                artifacts=self.artifacts,
                diagnostic_options=self.diagnostic,
                failures=self.failures,
                missing=self.missing,
            )
            self.report["qualified"] = not self.failures and not self.missing
            text = json.dumps(self.report, indent=2, sort_keys=False) + "\n"
            out = self.args.output.resolve()
            out.parent.mkdir(parents=True, exist_ok=True)
            out.write_text(text)
            if self.work.is_dir():
                (self.work / "qualification.json").write_text(text)
        verdict = "QUALIFIED" if self.report["qualified"] else "NOT QUALIFIED"
        print(f"=== {verdict}: {self.commit or self.args.commit} ({len(self.failures)} failures, "
              f"{len(self.missing)} missing) -> {self.args.output}", flush=True)
        for line in self.failures + self.missing:
            print(f"  - {line}", flush=True)
        return 0 if self.report["qualified"] else 1


def default_work(commit: str) -> Path:
    base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "sapphire-qualify"
    return base / f"{time.strftime('%Y%m%d-%H%M%S')}-{commit[:12]}"


def main(argv: Optional[Sequence[str]] = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--output", type=Path, help="Write the qualification report here (required)")
    ap.add_argument("--commit", default="HEAD", help="Candidate revision (default: HEAD)")
    ap.add_argument("--work", type=Path, help="Empty work directory outside any Sapphire project "
                    "(default: $XDG_CACHE_HOME/sapphire-qualify/<time>-<commit>)")
    ap.add_argument("--fixtures", type=Path, default=DEFAULT_FIXTURES, help="Staged fixture store")
    ap.add_argument("-j", "--jobs", type=int, default=0, help="CHECK_JOBS for make check / check-full")
    ap.add_argument('--suite-timeout', type=int, help='Per-suite seconds (GNU timeout); expiry fails qualification')
    ap.add_argument("--steps", type=lambda s: [x for x in s.split(",") if x],
                    help="Diagnostic: run only these step ids (report cannot qualify)")
    ap.add_argument("--no-isolation", action="store_true", help="Diagnostic: skip the offline sandbox (cannot qualify)")
    ap.add_argument("--probe-isolation", action="store_true", help="Enter the sandbox, print evidence and exit")
    args = ap.parse_args(argv)

    if args.suite_timeout is not None and args.suite_timeout <= 0:
        ap.error('--suite-timeout must be positive')
    if args.probe_isolation:
        try:
            wrapper: List[str] = []
            if platform.system() == "Linux":
                _enter_linux_netns()
            elif platform.system() == "Darwin":
                wrapper = ["sandbox-exec", "-p", DARWIN_PROFILE]
            else:
                raise Unavailable(f"no offline sandbox for {platform.system()}")
            print(json.dumps(probe_offline(wrapper, dict(os.environ))))
            return 0
        except (Unavailable, StepFailed, OSError) as e:
            print(f"error: {e}", file=sys.stderr)
            return 1
    if not args.output:
        ap.error("--output is required")
    if args.work is None:
        p = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--verify", f"{args.commit}^{{commit}}"],
                           stdout=subprocess.PIPE, text=True)
        args.work = default_work(p.stdout.strip() or "unknown")
    return Qualifier(args).execute()


if __name__ == "__main__":
    sys.exit(main())
