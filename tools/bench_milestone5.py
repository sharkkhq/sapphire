#!/usr/bin/env python3
"""Milestone 5 Benchmark Harness (WISHLIST.md Section 9.2).

Measures all 6 reproducible compiler & warm-session workloads:
  1. glyf_warm            - Unchanged GLYF application, warm cache, fresh CLI process (<5 ms goal)
  2. private_leaf_edit    - Private leaf edit through usable executable (<10 ms goal)
  3. glyf_clean           - Clean GLYF build through final image (<25 ms goal)
  4. compiler_self_build  - One compiler self-build, not two-stage bootstrap (<100 ms goal)
  5. serve_warm_single_fn - One-function diagnostics in a warm `sapphire serve` session (<5 ms goal)
  6. multi_mod_leaf_edit  - Multi-module Hydro project (--no-image-cache), non-inlined private leaf size change (<10 ms goal)
"""

import argparse
import hashlib
import json
import os
import platform
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time


ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))


def detect_host_abi():
    sysname = platform.system().lower()
    mach = platform.machine().lower()
    if sysname == "darwin":
        return "darwin_a64" if mach in ("arm64", "aarch64") else "darwin_x64"
    if mach in ("arm64", "aarch64"):
        return "aapcs64"
    return "sysv_x64"


def detect_cpu():
    try:
        with open("/proc/cpuinfo", "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.lower().startswith("model name"):
                    return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return platform.processor() or platform.machine()


def git_state():
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=ROOT, stderr=subprocess.DEVNULL,
                                       text=True).strip()

    try:
        return {"git_rev": git("rev-parse", "HEAD"),
                "tracked_changes": bool(git("status", "--porcelain", "-uno"))}
    except (OSError, subprocess.CalledProcessError):
        return {"git_rev": "unknown", "tracked_changes": None}


def wait_child(proc):
    _, status, usage = os.wait4(proc.pid, 0)
    proc.returncode = os.waitstatus_to_exitcode(status)
    return usage


def peak_kb(usage):
    return usage.ru_maxrss // 1024 if sys.platform == "darwin" else usage.ru_maxrss


def run_timed_cmd(cmd, directory):
    # Never block wait4 on a full diagnostics pipe.
    with tempfile.TemporaryFile(dir=directory) as log:
        start = time.perf_counter_ns()
        with subprocess.Popen(cmd, cwd=ROOT, stdout=log, stderr=log) as proc:
            usage = wait_child(proc)
            elapsed = time.perf_counter_ns() - start
            if proc.returncode:
                log.seek(0)
                raise RuntimeError(f"{' '.join(cmd)} exited {proc.returncode}: "
                                   f"{log.read().decode(errors='replace')}")
    return {"elapsed_ms": elapsed / 1e6, "peak_rss_kb": peak_kb(usage),
            "user_ms": usage.ru_utime * 1000, "system_ms": usage.ru_stime * 1000}


def result(name, goal, cache, samples, rss=None):
    times = [sample["elapsed_ms"] for sample in samples]
    median = statistics.median(times)
    return {
        "workload": name, "goal_ms": goal, "cache_state": cache,
        "median_ms": median, "p95_ms": sorted(times)[(95 * len(times) - 1) // 100],
        "goal_met": median < goal,
        "peak_rss_kb": rss if rss is not None else max(s["peak_rss_kb"] for s in samples),
        "emitted_bytes": samples[-1]["emitted_bytes"], "exec_verified": True,
        "samples": samples,
    }


def verify_exec(binary, name, expected):
    binary.chmod(0o755)
    args = ["version"] if name == "compiler_self_build" else []
    proc = subprocess.run([binary, *args], cwd=ROOT, capture_output=True, timeout=10)
    if proc.returncode != expected:
        raise RuntimeError(f"{binary} exited {proc.returncode}, expected {expected}")
    if name.startswith("glyf_") and b"usage: glyf inspect FILE" not in proc.stderr:
        raise RuntimeError(f"unexpected GLYF diagnostics: {proc.stderr!r}")
    if args and not proc.stdout.startswith(b"sapphire "):
        raise RuntimeError(f"invalid self-build version: {proc.stdout!r}")


def leaf_span(base, source, binary):
    # --map forces a fresh build. Keep it off the incremental path and
    # compare against its clean image before trusting the symbol addresses.
    symbols = binary.with_suffix(".map")
    clean = binary.parent / "reference" / binary.name
    clean.parent.mkdir(exist_ok=True)
    clean.unlink(missing_ok=True)
    symbols.unlink(missing_ok=True)
    subprocess.run([*base, "--no-cache", "--map", symbols, source, "-o", clean],
                   cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
    if clean.read_bytes() != binary.read_bytes():
        raise RuntimeError("incremental image differs from clean build")
    addresses = {}
    for line in symbols.read_text().splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[1] in ("leaf.private_leaf", "leaf.entry_leaf"):
            addresses[parts[1]] = int(parts[0], 16)
    span = addresses["leaf.entry_leaf"] - addresses["leaf.private_leaf"]
    if span <= 0:
        raise RuntimeError(f"invalid leaf layout: {addresses}")
    return span


def bench_build(sapphire, target, jobs, runs, tmpdir, name, goal, cache, source, edit=None):
    directory = Path(tmpdir) / name
    directory.mkdir()
    binary = directory / "image"
    report = directory / "work.json"
    base = [sapphire, "build", "--target", target]
    if jobs:
        base += ["-j", str(jobs)]
    if target.startswith("darwin_"):
        base.append("--sign-macho")
    multi = name == "multi_mod_leaf_edit"
    clean = cache == "cold/disabled"
    if name == "compiler_self_build":
        base.append("--no-legacy-hydro-text")
    elif not multi:
        base.append("--prune")
    cmd = base + (["--no-cache"] if clean else ["--cache-dir", str(directory / "cache")])
    if multi:
        cmd.append("--no-image-cache")
    cmd += ["--cache-report", str(report), source, "-o", str(binary)]

    samples = []
    previous_span = previous_exit = None
    # Index -1 primes only the workloads that require a warm cache.
    for index in range(0 if clean else -1, runs):
        expected = edit(index) if edit else int(name.startswith("glyf_"))
        if edit and expected == previous_exit:
            raise RuntimeError("edit must change the exit code")
        previous_exit = expected
        binary.unlink(missing_ok=True)
        report.unlink(missing_ok=True)
        sample = run_timed_cmd(cmd, directory)
        verify_exec(binary, name, expected)
        work = json.loads(report.read_bytes())
        functions = work.pop("functions")
        if work["image_hit"] is not (name == "glyf_warm" and index >= 0):
            raise RuntimeError(f"unexpected image cache state: {work}")
        if clean and (work["status"] != "cache disabled" or not work["encoded_fns"]):
            raise RuntimeError(f"expected a clean build: {work}")
        if multi:
            span = leaf_span(base, source, binary)
            if span == previous_span:
                raise RuntimeError(f"private_leaf size did not change: {span}")
            previous_span = span
            work["leaf_span_bytes"] = span
            if index >= 0 and (not work["fragment_hits"] or not any(
                f["name"] == "private_leaf" and f["action"] == "lowered" for f in functions
            )):
                raise RuntimeError(f"expected a changed private leaf and fragment reuse: {work}")
        if index >= 0:
            sample.update(emitted_bytes=binary.stat().st_size, exit_code=expected, counters=work)
            samples.append(sample)
    return result(name, goal, cache, samples)


def bench_glyf_warm(*args):
    return bench_build(*args, "glyf_warm", 5, "warm", "tools/glyf/main.asm")


def bench_glyf_clean(*args):
    return bench_build(*args, "glyf_clean", 25, "cold/disabled", "tools/glyf/main.asm")


def bench_compiler_self_build(*args):
    return bench_build(*args, "compiler_self_build", 100, "cold/disabled", "src/sapphire.asm")


def bench_private_leaf_edit(sapphire, target, jobs, runs, tmpdir):
    proj_dir = os.path.join(tmpdir, "leaf_proj")
    os.makedirs(proj_dir, exist_ok=True)

    leaf_path = os.path.join(proj_dir, "leaf.asm")
    main_path = os.path.join(proj_dir, "main.asm")

    def write_leaf(val):
        with open(leaf_path, "w", encoding="utf-8") as f:
            f.write(
                f"region text, exec, align=16\n"
                f"contract get_code\n"
                f"\toutputs abi.ret0\n"
                f"\tclobbers abi.ret0\n"
                f"\tstack_max 0\n"
                f"\tstack_net 0\n"
                f"end\n"
                f"get_code:\n"
                f"\tdo\n"
                f"\t\tlet r @ abi.ret0\n"
                f"\t\tr = {val}\n"
                f"\t\tret\n"
                f"\tend\n"
                f"end\n"
            )

    with open(main_path, "w", encoding="utf-8") as f:
        f.write(
            'import "std/host_exe.asm" as host\n'
            'import "leaf.asm" as leaf\n'
            "org host.ORG_BASE\n"
            "emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)\n"
            "emit host.start_main(entry_fn=main)\n"
            "emit leaf.text\n"
            "main:\n"
            "\tdo\n"
            "\t\tframe save abi.lr, align 16\n"
            "\t\t\tinvoke leaf.get_code\n"
            "\t\tend\n"
            "\t\tret\n"
            "\tend\n"
            "align host.PAGE_SIZE\n"
            "text_end:\n"
            "emit host.footer\n"
            "mem_end:\n"
        )

    def edit(index):
        code = 10 if index < 0 else 20 + index
        write_leaf(code)
        return code & 0xFF

    return bench_build(sapphire, target, jobs, runs, tmpdir, "private_leaf_edit", 10,
                       "warm+1edit", main_path, edit)


def bench_serve_warm_single_fn(sapphire, target, jobs, runs, tmpdir):
    sample_asm = os.path.join(tmpdir, "serve_bench.asm")
    src_v1 = (
        "contract add_one\n"
        "\tinputs abi.arg0\n"
        "\toutputs abi.ret0\n"
        "\tclobbers abi.arg0, flags\n"
        "\tstack_max 0\n"
        "\tstack_net 0\n"
        "end\n"
        "add_one:\n"
        "\tdo\n"
        "\t\tlet a @ abi.arg0, r @ abi.ret0\n"
        "\t\ta += 1\n"
        "\t\tr := a\n"
        "\t\tret\n"
        "\tend\n"
    )
    with open(sample_asm, "w", encoding="utf-8") as f:
        f.write(src_v1)

    samples = []
    with subprocess.Popen([sapphire, "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          cwd=ROOT, text=True) as proc:
        req_id = 0

        def rpc(method, params=None):
            nonlocal req_id
            req_id += 1
            msg = {"jsonrpc": "2.0", "id": req_id, "method": method}
            if params is not None:
                msg["params"] = params
            request = json.dumps(msg) + "\n"
            start = time.perf_counter_ns()
            proc.stdin.write(request)
            proc.stdin.flush()
            line = proc.stdout.readline()
            elapsed = time.perf_counter_ns() - start
            response = json.loads(line)
            if (response.get("id") != req_id or response.get("jsonrpc") != "2.0"
                    or "error" in response or "result" not in response):
                raise RuntimeError(f"invalid {method} response: {response}")
            return response["result"], elapsed / 1e6

        params = {"file": sample_asm, "targets": [target], "only": ["add_one"], "report_cache": True}
        rpc("initialize")
        for index in range(-1, runs):
            work, elapsed = rpc("check", params)
            if (work.get("ok") is not True or work.get("proven") != 1 or any(
                    work.get(k) != 0 for k in ("errors", "violations", "unproven", "findings"))):
                raise RuntimeError(f"expected one proven function: {work}")
            if work.get("diagnostic_hit") is not (index >= 0):
                raise RuntimeError(f"unexpected diagnostic cache state: {work}")
            if index >= 0:
                # The cached verdict describes the original proof, not fresh work.
                for key in ("reused_fns", "lowered_fns", "relinked_fns", "reproved_fns", "proof_hits"):
                    del work[key]
                samples.append({"elapsed_ms": elapsed, "emitted_bytes": 0, "counters": work})

        Path(sample_asm).write_text(src_v1.replace("stack_net 0", "stack_net 16"))
        bad, _ = rpc("check", params)
        if (bad.get("diagnostic_hit") is not False or bad.get("ok") is not False
                or bad.get("violations") != 1 or bad.get("errors") != 0):
            raise RuntimeError(f"expected a stack contract violation after edit: {bad}")
        rpc("shutdown")
        proc.stdin.close()
        usage = wait_child(proc)
        if proc.returncode:
            raise RuntimeError(f"serve exited {proc.returncode}")

    return result("serve_warm_single_fn", 5, "warm_session", samples, peak_kb(usage))


def bench_multi_mod_leaf_edit(sapphire, target, jobs, runs, tmpdir):
    proj_dir = os.path.join(tmpdir, "multi_mod_hydro")
    os.makedirs(proj_dir, exist_ok=True)

    types_path = os.path.join(proj_dir, "types.hydro")
    leaf_path = os.path.join(proj_dir, "leaf.hydro")
    mid_path = os.path.join(proj_dir, "mid.hydro")
    main_path = os.path.join(proj_dir, "main.hydro")

    with open(types_path, "w", encoding="utf-8") as f:
        f.write("export struct Pair\n\ta: u64\n\tb: u64\nend\n")

    with open(mid_path, "w", encoding="utf-8") as f:
        f.write(
            'import "types.hydro" as types\n'
            'import "leaf.hydro" as leaf\n'
            "region text\n"
            "export function compute_pair(p: *const types.Pair): u64\n"
            "\tlocal s: u64 = p.a + p.b\n"
            "\treturn s + leaf.entry_leaf(p.a)\n"
            "end\n"
            "export function unrelated_mid(x: u64): u64\n"
            "\treturn (x * 2) + 1\n"
            "end\n"
            "end\n"
        )

    with open(main_path, "w", encoding="utf-8") as f:
        f.write(
            'import "types.hydro" as types\n'
            'import "leaf.hydro" as leaf\n'
            'import "mid.hydro" as mid\n'
            "region text\n"
            "export function main(): i64\n"
            "\tlocal p: types.Pair\n"
            "\tp.a = 5\n"
            "\tp.b = 7\n"
            "\tlocal r1: u64 = mid.compute_pair(&p)\n"
            "\tlocal r2: u64 = mid.unrelated_mid(3)\n"
            "\tlocal r3: u64 = leaf.unrelated_leaf(4)\n"
            "\treturn (r1 + r2 + r3) as i64\n"
            "end\n"
            "end\n"
        )

    def write_leaf(extra_adds, delta):
        # Vary code size of non-inlined private_leaf on every iteration
        adds = "".join("\t\tacc = acc + 1\n" for _ in range(extra_adds))
        with open(leaf_path, "w", encoding="utf-8") as f:
            f.write(
                "region text\n"
                "noinline function private_leaf(x: u64): u64\n"
                "\tlocal acc: u64 = x\n"
                "\tlocal i: u64 = 0\n"
                "\twhile i < 2 do\n"
                f"{adds}"
                "\t\ti += 1\n"
                "\tend\n"
                f"\treturn acc + {delta}\n"
                "end\n"
                "export function entry_leaf(x: u64): u64\n"
                "\treturn private_leaf(x)\n"
                "end\n"
                "export function unrelated_leaf(x: u64): u64\n"
                "\treturn x + 10\n"
                "end\n"
                "end\n"
            )

    def edit(index):
        extra = 1 if index % 2 else 4
        delta = 10 + index
        write_leaf(extra, delta)
        return (12 + (5 + 2 * extra + delta) + 7 + 14) & 0xFF

    return bench_build(sapphire, target, jobs, runs, tmpdir, "multi_mod_leaf_edit", 10,
                       "frag+size_edit", main_path, edit)


def main():
    ap = argparse.ArgumentParser(description="Sapphire Milestone 5 benchmark harness")
    ap.add_argument("--sapphire", default=os.path.join(ROOT, "sapphire"), help="Path to sapphire binary")
    ap.add_argument("--target", default=detect_host_abi(), help="Target ABI (default: host ABI)")
    ap.add_argument("--runs", type=int, default=5, help="Timed iterations per workload (default: 5)")
    ap.add_argument("-j", "--jobs", type=int, default=0, help="Worker count (0=auto)")
    ap.add_argument("--profile", default="default", help="Profile label to record")
    ap.add_argument("--workloads", default="all", help="Comma-separated workload names or 'all'")
    ap.add_argument("--json", action="store_true", help="Emit structured JSON report")
    args = ap.parse_args()

    if args.runs <= 0 or args.jobs < 0:
        ap.error("--runs must be positive and --jobs nonnegative")
    if args.target != detect_host_abi():
        ap.error("execution validation requires the native ABI")
    sapphire = os.path.abspath(args.sapphire)
    if not os.path.isfile(sapphire):
        sys.stderr.write(f"error: sapphire binary not found: {sapphire}\n")
        return 1

    all_benches = [
        ("glyf_warm", bench_glyf_warm),
        ("private_leaf_edit", bench_private_leaf_edit),
        ("glyf_clean", bench_glyf_clean),
        ("compiler_self_build", bench_compiler_self_build),
        ("serve_warm_single_fn", bench_serve_warm_single_fn),
        ("multi_mod_leaf_edit", bench_multi_mod_leaf_edit),
    ]
    names = {name for name, _ in all_benches}
    requested = names if args.workloads == "all" else set(args.workloads.split(","))
    if not requested <= names:
        ap.error(f"unknown workloads: {sorted(requested - names)}")
    selected = [bench for bench in all_benches if bench[0] in requested]

    meta = {
        **git_state(),
        "sapphire_sha256": hashlib.sha256(Path(sapphire).read_bytes()).hexdigest(),
        "harness_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "cpu": detect_cpu(),
        "os": f"{platform.system()} {platform.release()}",
        "target": args.target,
        "workers": args.jobs if args.jobs > 0 else "auto",
        "profile": args.profile,
        "runs": args.runs,
        "sapphire": sapphire,
        "rss_scope": "wait4 child process high-water mark including pre-exec launcher",
    }

    results = []
    with tempfile.TemporaryDirectory(dir=ROOT, prefix=".bench_m5_") as tmpdir:
        for _, fn in selected:
            results.append(fn(sapphire, args.target, args.jobs, args.runs, tmpdir))

    report = {"meta": meta, "workloads": results}
    if args.json:
        print(json.dumps(report, indent=2))
        return 0

    print(
        f"Sapphire Milestone 5 Benchmarks | rev={meta['git_rev']} | target={meta['target']} | "
        f"workers={meta['workers']} | profile={meta['profile']} | runs={meta['runs']}"
    )
    print(f"Host: {meta['cpu']} ({meta['os']})")
    print(
        f"{'Workload':<22} {'Cache':<14} {'Median ms':>10} {'p95 ms':>10} {'Goal ms':>9} {'RSS KB':>9} {'Bytes':>9} {'Goal':>6}"
    )
    print("-" * 96)
    for r in results:
        print(
            f"{r['workload']:<22} {r['cache_state']:<14} {r['median_ms']:>10.3f} {r['p95_ms']:>10.3f} "
            f"{r['goal_ms']:>9.1f} {r['peak_rss_kb']:>9d} {r['emitted_bytes']:>9d} {'met' if r['goal_met'] else 'MISS':>6}"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
