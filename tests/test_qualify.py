#!/usr/bin/env python3
"""Fail-closed checks for tools/qualify.py, its fixtures and suite reports."""

from __future__ import annotations

import argparse
import json
import os
import platform
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import qualify  # noqa: E402
import qualify_fixtures as fixtures  # noqa: E402
import run_suites  # noqa: E402

SCRATCH = Path(os.environ.get("TMPDIR") or ROOT / ".cache")


def scratch() -> tempfile.TemporaryDirectory:
    SCRATCH.mkdir(parents=True, exist_ok=True)
    return tempfile.TemporaryDirectory(prefix="test_qualify.", dir=SCRATCH)


def git(cwd: Path, *args: str) -> str:
    return subprocess.run(["git", "-C", str(cwd), *args], check=True, stdout=subprocess.PIPE, text=True,
                          env={**os.environ, "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t",
                               "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t"}).stdout.strip()


class Registry(unittest.TestCase):
    def test_milestone_suites_are_registered(self):
        reg = run_suites.registry(["check", "full"], "./sapphire", "./defogger", 2)
        names = {s["name"] for rows in reg["tiers"].values() for s in rows}
        self.assertEqual(sorted(reg["milestones"]), [str(m) for m in range(1, 9)])
        for m, suites in reg["milestones"].items():
            for s in suites:
                self.assertIn(s, names, f"milestone {m} suite {s} is not registered")

    def test_report_names_missing_results_and_skips(self):
        with scratch() as d:
            d = Path(d)
            log = d / "a.log"
            log.write_text("ok\n  SKIP: no device\n--skip-bootstrap is not a skip\n[skip] optional\n")
            a = run_suites.Suite("a", "true", 1.0)
            b = run_suites.Suite("b", "true", 1.0)
            out = d / "r.json"
            run_suites.write_report(out, "check", "check", None, 1, [a, b], [(a, 0, 0.1, log)], 0.2, False)
            r = json.loads(out.read_text())
        self.assertEqual(r["missing"], ["b"])
        self.assertFalse(r["complete"])
        self.assertEqual(r["results"][0]["skips"], ["SKIP: no device", "[skip] optional"])


class Evaluate(unittest.TestCase):
    def make(self, work: Path, **kw) -> qualify.Qualifier:
        args = argparse.Namespace(no_isolation=False, steps=None, work=work, jobs=0, commit="HEAD",
                                  fixtures=work / "fx", output=work / "out.json")
        for k, v in kw.items():
            setattr(args, k, v)
        q = qualify.Qualifier(args)
        q.steps = [{"id": s, "outcome": "pass", "required": True} for s in qualify.REQUIRED_STEPS]
        q.registry = {"tiers": {"check": [{"name": "a"}, {"name": "b", "capabilities": ["amd-kfd"]}],
                                "full": [{"name": "a"}, {"name": "c"}]},
                      "milestones": {str(i): ['c' if i == 7 else 'a'] for i in range(1, 9)}}
        q.capabilities = {"amd-kfd": {"available": False, "detail": "/dev/kfd"}}
        q.reports.mkdir(parents=True)
        for tier, names in (("check", "ab"), ("full", "ac")):
            rows = [{"name": n, "outcome": "pass", "rc": 0} for n in names]
            (q.reports / f"{'check' if tier == 'check' else 'full'}.json").write_text(json.dumps(
                {"schema": run_suites.REPORT_SCHEMA, "tier": tier, "ci_group": None, "complete": True,
                 "results": rows, "passed": len(rows)}))
        return q

    def edit(self, q: qualify.Qualifier, tier: str, fn) -> None:
        path = q.reports / f"{tier}.json"
        data = json.loads(path.read_text())
        fn(data)
        path.write_text(json.dumps(data))

    def test_complete_evidence_qualifies(self):
        with scratch() as d:
            q = self.make(Path(d))
            q.evaluate()
            self.assertEqual((q.failures, q.missing), ([], []))
            self.assertTrue(all(m["pass"] for m in q.report["milestones"].values()))
            gaps = q.report["coverage"]["unavailable"]
            self.assertEqual([(g["name"], g["suites"]) for g in gaps], [("amd-kfd", ["b"])])

    def test_empty_corpus_and_false_passes(self):
        with self.assertRaisesRegex(qualify.StepFailed, 'missing corpus'):
            qualify.validate_corpus({'ok': True})
        with scratch() as d:
            q = self.make(Path(d))
            self.edit(q, 'check', lambda r: r['results'][1].update(rc=1))
            self.edit(q, 'full', lambda r: r['results'].append(r['results'][0]))
            del q.registry['milestones']['4']
            q.evaluate()
            self.assertIn('suite check/b: rc=1', q.failures)
            self.assertIn('suite report full: duplicate result', q.failures)
            self.assertIn('expected exit criteria for milestones 1-8', q.missing)

    def test_missing_suite_result_fails_closed(self):
        with scratch() as d:
            q = self.make(Path(d))
            self.edit(q, "full", lambda r: r["results"].pop())
            q.evaluate()
            self.assertIn("suite full/c: no result", q.missing)
            self.assertFalse(q.report["milestones"]["7"]["pass"])

    def test_failed_suite_and_incomplete_run(self):
        with scratch() as d:
            q = self.make(Path(d))
            self.edit(q, "check", lambda r: r["results"][1].update(outcome="fail", rc=3) or r.update(complete=False))
            q.evaluate()
            self.assertIn("suite check/b: rc=3", q.failures)
            self.assertIn("suite report check: run incomplete", q.missing)

    def test_absent_report_and_unrun_step(self):
        with scratch() as d:
            q = self.make(Path(d))
            (q.reports / "check.json").unlink()
            q.steps = [s for s in q.steps if s["id"] != "corpus"]
            q.steps[1]["outcome"] = "skipped"
            q.evaluate()
            self.assertIn("suite report check: absent", q.missing)
            self.assertIn("step corpus: not recorded", q.missing)
            self.assertIn("step isolation: skipped", q.missing)

    def test_diagnostic_options_never_qualify(self):
        with scratch() as d:
            q = self.make(Path(d), no_isolation=True)
            q.evaluate()
            self.assertTrue(any("--no-isolation" in f for f in q.failures))

    def test_unregistered_milestone_suite(self):
        with scratch() as d:
            q = self.make(Path(d))
            q.registry["milestones"]["8"] = ["gone"]
            q.evaluate()
            self.assertIn("milestone 8: gone is not registered in a qualification tier", q.missing)

    def test_work_inside_project_is_rejected(self):
        with scratch() as d:
            q = self.make(Path(d))
            q.work = ROOT / ".cache" / "nested-qualify-work"
            rec = {"id": "source", "commands": []}
            with self.assertRaisesRegex(qualify.StepFailed, "inside Sapphire project"):
                q.s_source(rec)


class Fixtures(unittest.TestCase):
    def test_git_and_file_pins(self):
        with scratch() as d:
            d = Path(d)
            repo = d / "repo"
            repo.mkdir()
            git(repo, "init", "-q")
            (repo / "a.txt").write_text("pinned\n")
            git(repo, "add", "a.txt")
            git(repo, "commit", "-qm", "x")
            commit = git(repo, "rev-parse", "HEAD")
            host = d / "font.ttf"
            host.write_bytes(b"glyphs")
            manifest = {"schema": 1, "fixtures": [
                {"id": "solver", "kind": "git", "required": True, "url": str(repo), "commit": commit,
                 "tree": git(repo, "rev-parse", "HEAD^{tree}"),
                 "content_sha256": fixtures.archive_digest(fixtures.git_archive(repo / ".git", commit))},
                {"id": "font", "kind": "file", "path": str(host), "sha256": fixtures.sha256_file(host)},
            ]}
            store = d / "store"
            results = {r["id"]: r for r in fixtures.stage(manifest, store)}
            self.assertEqual({k: r["status"] for k, r in results.items()}, {"solver": "ok", "font": "ok"})
            out = fixtures.materialize(manifest["fixtures"][0], store, d / "unpacked")
            self.assertEqual((out / "a.txt").read_text(), "pinned\n")

            host.write_bytes(b"changed after staging")
            manifest["fixtures"][0]["content_sha256"] = "0" * 64
            results = {r["id"]: r for r in fixtures.verify(manifest, store)}
            self.assertEqual(results["font"]["status"], "mismatch")
            self.assertEqual(results["solver"]["status"], "mismatch")
            self.assertEqual([r["id"] for r in fixtures.blocking(list(results.values()))], ["solver"])

    def test_repository_manifest_is_valid(self):
        m = fixtures.load_manifest()
        names = {s["name"] for rows in run_suites.registry(["check", "full"], "./sapphire", "./defogger", 2)["tiers"].values()
                 for s in rows}
        for fx in m["fixtures"]:
            for s in fx.get("suites", []):
                self.assertIn(s, names, f"fixture {fx['id']} names unknown suite {s}")


class Isolation(unittest.TestCase):
    @unittest.skipUnless(platform.system() == "Linux", "Linux namespace sandbox")
    def test_probe_is_offline(self):
        p = subprocess.run([sys.executable, str(ROOT / "tools" / "qualify.py"), "--probe-isolation"],
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        if p.returncode != 0 and "unshare" in p.stderr:
            self.skipTest(f"unprivileged namespaces unavailable: {p.stderr.strip()}")
        self.assertEqual(p.returncode, 0, p.stderr)
        ev = json.loads(p.stdout)
        self.assertEqual(ev["interfaces"], ["lo"])
        self.assertTrue(ev["loopback"])
        self.assertEqual(ev["uid"], os.getuid())


if __name__ == "__main__":
    unittest.main(verbosity=1)
