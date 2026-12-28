"""Native regression checks for the release benchmark protocol."""

import json
from pathlib import Path
import statistics
import subprocess
import sys
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import bench_milestone5 as bench

BENCH = [sys.executable, str(ROOT / "tools/bench_milestone5.py")]


class BenchmarkTest(unittest.TestCase):
    def test_validated_samples(self):
        report = json.loads(subprocess.check_output([*BENCH, "--runs", "2", "--json"], cwd=ROOT))
        workloads = {row["workload"]: row for row in report["workloads"]}
        for row in workloads.values():
            samples = row["samples"]
            self.assertEqual(len(samples), 2)
            times = [sample["elapsed_ms"] for sample in samples]
            self.assertEqual(row["median_ms"], statistics.median(times))
            self.assertEqual(row["p95_ms"], max(times))
            self.assertGreater(row["peak_rss_kb"], 0)
        for sample in workloads["glyf_warm"]["samples"]:
            self.assertTrue(sample["counters"]["image_hit"])
        for name in ("glyf_clean", "compiler_self_build"):
            for sample in workloads[name]["samples"]:
                self.assertGreater(sample["counters"]["encoded_fns"], 0)
                self.assertEqual(sample["counters"]["reused_fns"], 0)
        for name in ("private_leaf_edit", "multi_mod_leaf_edit"):
            first, second = workloads[name]["samples"]
            self.assertNotEqual(first["exit_code"], second["exit_code"])
        spans = [s["counters"]["leaf_span_bytes"] for s in workloads["multi_mod_leaf_edit"]["samples"]]
        self.assertNotEqual(*spans)
        for sample in workloads["serve_warm_single_fn"]["samples"]:
            self.assertEqual(sample["counters"]["proven"], 1)
            self.assertIs(sample["counters"]["diagnostic_hit"], True)

    def test_rejects_stale_executable(self):
        with patch.object(Path, "chmod"), patch.object(subprocess, "run") as execute:
            execute.return_value.returncode = 20
            with self.assertRaisesRegex(RuntimeError, "exited 20, expected 21"):
                bench.verify_exec(Path("stale"), "private_leaf_edit", 21)

    def test_rejects_incomplete_runs(self):
        for args in (["--runs", "0"], ["--workloads", "glyf_clean,missing"]):
            proc = subprocess.run([*BENCH, "--json", *args], capture_output=True, cwd=ROOT)
            self.assertNotEqual(proc.returncode, 0)
            self.assertFalse(proc.stdout)


if __name__ == "__main__":
    unittest.main()
