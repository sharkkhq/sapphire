#!/usr/bin/env python3
"""Milestone 5 Benchmark Harness (WISHLIST.md Section 4).

Measures all 6 reproducible compiler & warm-session workloads:
  1. glyf_warm            - Unchanged GLYF application, warm cache, fresh CLI process (<5 ms goal)
  2. private_leaf_edit    - Private leaf edit through usable executable (<10 ms goal)
  3. glyf_clean           - Clean GLYF build through final image (<25 ms goal)
  4. compiler_self_build  - One compiler self-build, not two-stage bootstrap (<100 ms goal)
  5. serve_warm_single_fn - One-function diagnostics in a warm `sapphire serve` session (<5 ms goal)
  6. multi_mod_leaf_edit  - Multi-module Hydro project (--no-image-cache), non-inlined private leaf size change (<10 ms goal)
"""

import argparse
import json
import os
import platform
import shutil
import statistics
import subprocess
import sys
import tempfile
import time


ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))


def detect_host_abi():
    sysname = platform.system().lower()
    mach = platform.machine().lower()
    if sysname == "darwin" and mach in ("arm64", "aarch64"):
        return "darwin_a64"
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


def detect_git_rev():
    try:
        out = subprocess.check_output(
            ["git", "rev-parse", "--short", "HEAD"],
            cwd=ROOT,
            stderr=subprocess.DEVNULL,
            text=True,
        ).strip()
        return out or "unknown"
    except Exception:
        return "unknown"


def run_timed_cmd(cmd, cwd=ROOT, env=None):
    """Run cmd via Popen + os.wait4 to capture exact wall time (ms) and per-child peak RSS (KB)."""
    t0 = time.perf_counter()
    proc = subprocess.Popen(
        cmd,
        cwd=cwd,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    _, status, rusage = os.wait4(proc.pid, 0)
    dt_ms = (time.perf_counter() - t0) * 1000.0
    stdout = proc.stdout.read()
    stderr = proc.stderr.read()
    proc.stdout.close()
    proc.stderr.close()
    rc = os.waitstatus_to_exitcode(status)
    # On Linux ru_maxrss is KiB; on macOS it is bytes.
    rss_kb = int(rusage.ru_maxrss // 1024) if platform.system() == "Darwin" else int(rusage.ru_maxrss)
    if rc != 0:
        raise RuntimeError(
            f"Command failed (rc={rc}): {' '.join(cmd)}\nstdout: {stdout.decode(errors='replace')}\nstderr: {stderr.decode(errors='replace')}"
        )
    return dt_ms, rss_kb


def summarize(samples_ms):
    s = sorted(samples_ms)
    med = statistics.median(s)
    p95_idx = min(len(s) - 1, max(0, int((len(s) - 1) * 0.95 + 0.999)))
    p95 = s[p95_idx]
    return round(med, 3), round(p95, 3)


def verify_exec(bin_path, args=None, expected_rc=0, expect_stderr=None):
    os.chmod(bin_path, 0o755)
    res = subprocess.run(
        [bin_path] + (args or []),
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE if expect_stderr else subprocess.DEVNULL,
        check=False,
    )
    if res.returncode != expected_rc:
        raise RuntimeError(
            f"Built binary {bin_path} exited with {res.returncode}, expected {expected_rc}"
        )
    if expect_stderr:
        err_txt = (res.stderr or b"").decode("utf-8", errors="replace")
        if expect_stderr not in err_txt:
            raise RuntimeError(
                f"Built binary {bin_path} stderr missing {expect_stderr!r}: {err_txt!r}"
            )


def bench_glyf_warm(sapphire, target, jobs, runs, tmpdir):
    cache_dir = os.path.join(tmpdir, "cache_glyf_warm")
    out_bin = os.path.join(tmpdir, "glyf_warm.bin")
    base_cmd = [sapphire, "build", "--prune", "--target", target, "--cache-dir", cache_dir]
    if jobs > 0:
        base_cmd += ["-j", str(jobs)]
    if target == "darwin_a64":
        base_cmd += ["--sign-macho"]
    base_cmd += ["tools/glyf/main.asm", "-o", out_bin]

    # Warm-up run
    run_timed_cmd(base_cmd)
    verify_exec(out_bin, [], expected_rc=1, expect_stderr="usage: glyf")

    times = []
    peak_rss = 0
    for _ in range(runs):
        dt, rss = run_timed_cmd(base_cmd)
        times.append(dt)
        peak_rss = max(peak_rss, rss)

    verify_exec(out_bin, [], expected_rc=1, expect_stderr="usage: glyf")
    med, p95 = summarize(times)
    return {
        "workload": "glyf_warm",
        "goal_ms": 5.0,
        "cache_state": "warm",
        "median_ms": med,
        "p95_ms": p95,
        "peak_rss_kb": peak_rss,
        "emitted_bytes": os.path.getsize(out_bin),
        "exec_verified": True,
    }


def bench_private_leaf_edit(sapphire, target, jobs, runs, tmpdir):
    proj_dir = os.path.join(tmpdir, "leaf_proj")
    os.makedirs(proj_dir, exist_ok=True)
    cache_dir = os.path.join(tmpdir, "cache_leaf")
    out_bin = os.path.join(proj_dir, "app.bin")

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

    cmd = [sapphire, "build", "--prune", "--target", target, "--cache-dir", cache_dir]
    if jobs > 0:
        cmd += ["-j", str(jobs)]
    if target == "darwin_a64":
        cmd += ["--sign-macho"]
    cmd += [main_path, "-o", out_bin]

    # Warm-up
    write_leaf(10)
    run_timed_cmd(cmd, cwd=ROOT)
    verify_exec(out_bin, expected_rc=10)

    times = []
    peak_rss = 0
    for i in range(runs):
        code = 20 + (i % 40)
        write_leaf(code)
        dt, rss = run_timed_cmd(cmd, cwd=ROOT)
        times.append(dt)
        peak_rss = max(peak_rss, rss)
        verify_exec(out_bin, expected_rc=code)

    med, p95 = summarize(times)
    return {
        "workload": "private_leaf_edit",
        "goal_ms": 10.0,
        "cache_state": "warm+1edit",
        "median_ms": med,
        "p95_ms": p95,
        "peak_rss_kb": peak_rss,
        "emitted_bytes": os.path.getsize(out_bin),
        "exec_verified": True,
    }


def bench_glyf_clean(sapphire, target, jobs, runs, tmpdir):
    out_bin = os.path.join(tmpdir, "glyf_clean.bin")
    cmd = [sapphire, "build", "--prune", "--no-cache", "--target", target]
    if jobs > 0:
        cmd += ["-j", str(jobs)]
    if target == "darwin_a64":
        cmd += ["--sign-macho"]
    cmd += ["tools/glyf/main.asm", "-o", out_bin]

    times = []
    peak_rss = 0
    for _ in range(runs):
        dt, rss = run_timed_cmd(cmd)
        times.append(dt)
        peak_rss = max(peak_rss, rss)

    verify_exec(out_bin, [], expected_rc=1, expect_stderr="usage: glyf")
    med, p95 = summarize(times)
    return {
        "workload": "glyf_clean",
        "goal_ms": 25.0,
        "cache_state": "cold/disabled",
        "median_ms": med,
        "p95_ms": p95,
        "peak_rss_kb": peak_rss,
        "emitted_bytes": os.path.getsize(out_bin),
        "exec_verified": True,
    }


def bench_compiler_self_build(sapphire, target, jobs, runs, tmpdir):
    out_bin = os.path.join(tmpdir, "sapphire_self.bin")
    cmd = [sapphire, "build", "--no-cache", "--target", target]
    if jobs > 0:
        cmd += ["-j", str(jobs)]
    if target == "darwin_a64":
        cmd += ["--sign-macho"]
    cmd += ["src/sapphire.asm", "-o", out_bin]

    times = []
    peak_rss = 0
    for _ in range(runs):
        dt, rss = run_timed_cmd(cmd)
        times.append(dt)
        peak_rss = max(peak_rss, rss)

    verify_exec(out_bin, ["version"], expected_rc=0)
    med, p95 = summarize(times)
    return {
        "workload": "compiler_self_build",
        "goal_ms": 100.0,
        "cache_state": "cold/disabled",
        "median_ms": med,
        "p95_ms": p95,
        "peak_rss_kb": peak_rss,
        "emitted_bytes": os.path.getsize(out_bin),
        "exec_verified": True,
    }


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

    proc = subprocess.Popen(
        [sapphire, "serve"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        cwd=ROOT,
        text=True,
        bufsize=1,
    )
    req_id = 0

    def rpc(method, params=None):
        nonlocal req_id
        req_id += 1
        msg = {"jsonrpc": "2.0", "id": req_id, "method": method}
        if params is not None:
            msg["params"] = params
        t0 = time.perf_counter()
        proc.stdin.write(json.dumps(msg) + "\n")
        proc.stdin.flush()
        line = proc.stdout.readline()
        dt_ms = (time.perf_counter() - t0) * 1000.0
        if not line:
            raise RuntimeError(f"sapphire serve EOF: {proc.stderr.read()}")
        resp = json.loads(line)
        return resp, dt_ms

    try:
        rpc("initialize")
        # Warm-up miss populates session cache
        r0, _ = rpc("check", {"file": sample_asm, "targets": [target], "only": ["add_one"]})
        if not r0.get("result", {}).get("ok"):
            raise RuntimeError(f"serve check failed: {r0}")

        times = []
        for _ in range(max(runs, 10)):
            r, dt = rpc("check", {"file": sample_asm, "targets": [target], "only": ["add_one"]})
            if not r.get("result", {}).get("ok"):
                raise RuntimeError(f"serve warm check failed: {r}")
            times.append(dt)

        # Verify immediate invalidation on file content edit
        with open(sample_asm, "w", encoding="utf-8") as f:
            f.write(src_v1.replace("stack_net 0", "stack_net 16"))
        r_bad, _ = rpc("check", {"file": sample_asm, "targets": [target], "only": ["add_one"]})
        if r_bad.get("result", {}).get("ok") is not False:
            raise RuntimeError(f"serve session cache failed to invalidate on edit: {r_bad}")

        rpc("shutdown")
    finally:
        proc.stdin.close()
        _, _, rusage = os.wait4(proc.pid, 0)
        proc.stdout.close()
        proc.stderr.close()

    rss_kb = int(rusage.ru_maxrss // 1024) if platform.system() == "Darwin" else int(rusage.ru_maxrss)
    med, p95 = summarize(times)
    return {
        "workload": "serve_warm_single_fn",
        "goal_ms": 5.0,
        "cache_state": "warm_session",
        "median_ms": med,
        "p95_ms": p95,
        "peak_rss_kb": rss_kb,
        "emitted_bytes": 0,
        "exec_verified": True,
    }


def bench_multi_mod_leaf_edit(sapphire, target, jobs, runs, tmpdir):
    proj_dir = os.path.join(tmpdir, "multi_mod_hydro")
    os.makedirs(proj_dir, exist_ok=True)
    cache_dir = os.path.join(tmpdir, "cache_multi_mod")
    out_bin = os.path.join(proj_dir, "app.bin")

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
                "function private_leaf(x: u64): u64\n"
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

    cmd = [sapphire, "build", "--no-image-cache", "--target", target, "--cache-dir", cache_dir]
    if jobs > 0:
        cmd += ["-j", str(jobs)]
    if target == "darwin_a64":
        cmd += ["--sign-macho"]
    cmd += [main_path, "-o", out_bin]

    # Warm-up: r1 = (5+7) + (5 + 2*1 + 3) = 22, r2 = 7, r3 = 14 -> 43
    write_leaf(1, 3)
    run_timed_cmd(cmd, cwd=ROOT)
    verify_exec(out_bin, expected_rc=43)

    times = []
    peak_rss = 0
    for i in range(runs):
        extra = 1 + (i % 4)
        delta = 10 + i
        expected = (12 + (5 + 2 * extra + delta) + 7 + 14) & 0xFF
        write_leaf(extra, delta)
        dt, rss = run_timed_cmd(cmd, cwd=ROOT)
        times.append(dt)
        peak_rss = max(peak_rss, rss)
        verify_exec(out_bin, expected_rc=expected)

    med, p95 = summarize(times)
    return {
        "workload": "multi_mod_leaf_edit",
        "goal_ms": 10.0,
        "cache_state": "frag+size_edit",
        "median_ms": med,
        "p95_ms": p95,
        "peak_rss_kb": peak_rss,
        "emitted_bytes": os.path.getsize(out_bin),
        "exec_verified": True,
    }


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
    selected = (
        [b for b in all_benches]
        if args.workloads == "all"
        else [b for b in all_benches if b[0] in set(args.workloads.split(","))]
    )

    meta = {
        "git_rev": detect_git_rev(),
        "cpu": detect_cpu(),
        "os": f"{platform.system()} {platform.release()}",
        "target": args.target,
        "workers": args.jobs if args.jobs > 0 else "auto",
        "profile": args.profile,
        "runs": args.runs,
        "sapphire": sapphire,
    }

    results = []
    tmpdir = tempfile.mkdtemp(prefix="sapphire_bench_m5_")
    try:
        for _, fn in selected:
            results.append(fn(sapphire, args.target, args.jobs, args.runs, tmpdir))
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)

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
        f"{'Workload':<22} {'Cache':<14} {'Median ms':>10} {'p95 ms':>10} {'Goal ms':>9} {'RSS KB':>9} {'Bytes':>9} {'Exec':>6}"
    )
    print("-" * 96)
    for r in results:
        print(
            f"{r['workload']:<22} {r['cache_state']:<14} {r['median_ms']:>10.3f} {r['p95_ms']:>10.3f} "
            f"{r['goal_ms']:>9.1f} {r['peak_rss_kb']:>9d} {r['emitted_bytes']:>9d} {'ok' if r['exec_verified'] else 'FAIL':>6}"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
