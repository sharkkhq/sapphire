#!/usr/bin/env python3
"""Focused release metadata and independent archive comparison regressions."""

import contextlib
import importlib.util
import io
import pathlib
import subprocess
import sys
import tarfile
import tempfile
import unittest
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location('verify_release', ROOT / 'tools' / 'verify_release.py')
release = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(release)
sys.path.insert(0, str(ROOT / 'tools'))
import release_gate


class ReleasePackaging(unittest.TestCase):
    def setUp(self):
        (ROOT / 'build').mkdir(exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(dir=ROOT / 'build')
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)

    def tar(self, name, data):
        with tarfile.open(name, 'w:gz') as archive:
            entry = tarfile.TarInfo('pkg/bin/tool')
            entry.mode = 0o755
            entry.size = len(data)
            archive.addfile(entry, io.BytesIO(data))

    def test_release_paths_remain_independent_of_milotic(self):
        # Studio was removed to break the compiler/consumer dependency cycle.
        for path in ('tools/build_release.sh', 'tools/verify_release.py', 'tools/publish_release.py',
                     'Makefile', 'tools/defogger/build.mk', 'tools/defogger/host.asm',
                     '.github/workflows/ci.yml', '.github/workflows/release.yml'):
            with self.subTest(path=path):
                self.assertNotRegex((ROOT / path).read_text(),
                                    r'(?i)milotic|--studio\b|DEFOGGER_STUDIO|\bSTUDIO\s*[=:]')

    def test_versions_and_tag_reconciliation(self):
        version = release.version_info(ROOT)
        self.assertEqual(version['sapphire'], '2.2.0')
        self.assertEqual(version['defogger'], version['sapphire'])
        self.assertEqual(version['hydro'], '0.4.0')
        self.assertEqual(version['stdlib'], '1.1.0')
        for args in ([], ['--release-tag'], ['--release-tag', 'v2.2.0'], ['--release-tag', 'ci-abc123']):
            result = subprocess.run([sys.executable, str(ROOT / 'tools/version.py'), *args], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
        invalid = subprocess.run([sys.executable, str(ROOT / 'tools/version.py'), '--release-tag', 'v2.2.1'], capture_output=True)
        self.assertNotEqual(invalid.returncode, 0)

    def test_archive_names_and_checksum_tampering(self):
        names = release.archive_names('v2.0.0')
        self.assertEqual(len(names), 6)
        self.assertEqual(len(set(names)), 6)
        for name in names:
            (self.root / name).write_bytes(name.encode())
        (self.root / 'SHA256SUMS').write_text(''.join(f'{release.file_digest(self.root / name)}  {name}\n' for name in names))
        self.assertEqual(len(release.checksums(self.root, names)), 6)
        (self.root / names[0]).write_bytes(b'tampered')
        with self.assertRaisesRegex(ValueError, 'does not match'):
            release.checksums(self.root, names)

    def test_release_needs_complete_evidence(self):
        with self.assertRaisesRegex(ValueError, 'all release reports'):
            release_gate.validate_assets('v2.0.0', [self.root / 'SHA256SUMS'])

    def benchmark_report(self):
        meta = dict(git_rev='candidate', tracked_changes=False, target='sysv_x64', runs=30,
                    os='Linux test', profile='default', cpu='AMD Ryzen 9 7950X 16-Core Processor')
        report = dict(meta=meta, workloads=[])
        for name, limit in release_gate.TARGETS.items():
            samples = [dict(elapsed_ms=1, emitted_bytes=1, exit_code=i,
                            counters=dict(image_hit=name == 'glyf_warm', status='cache disabled',
                                          encoded_fns=1, reused_fns=0, fragment_hits=1, leaf_span_bytes=i + 1,
                                          diagnostic_hit=True, ok=True, proven=1)) for i in range(30)]
            report['workloads'].append(dict(workload=name, goal_ms=limit, median_ms=1, p95_ms=1,
                                            goal_met=True, exec_verified=True, samples=samples))
        return report

    def test_recompute_benchmark_gate(self):
        report = self.benchmark_report()
        with contextlib.redirect_stderr(io.StringIO()) as warnings:
            release_gate.validate_benchmarks(report, 'candidate')
        self.assertEqual(warnings.getvalue(), '')
        first = report['workloads'][0]
        for sample in first['samples']:
            sample['elapsed_ms'] = first['goal_ms']
        with self.assertRaisesRegex(ValueError, 'inconsistent summary'):
            release_gate.validate_benchmarks(report, 'candidate')
        first['median_ms'] = first['p95_ms'] = first['goal_ms']
        with self.assertRaisesRegex(ValueError, 'inconsistent goal outcome'):
            release_gate.validate_benchmarks(report, 'candidate')
        first['goal_met'] = False
        with contextlib.redirect_stderr(io.StringIO()) as warnings:
            release_gate.validate_benchmarks(report, 'candidate')
        self.assertIn('advisory', warnings.getvalue())
        self.assertIn('glyf_warm: 5.000 ms (need <5 ms)', warnings.getvalue())
        report['workloads'].pop()
        with self.assertRaisesRegex(ValueError, 'all six'):
            release_gate.validate_benchmarks(report, 'candidate')

    def test_advisory_timing_does_not_mask_invalid_evidence(self):
        report = self.benchmark_report()
        rows = {row['workload']: row for row in report['workloads']}
        for name, elapsed in (('glyf_warm', 6), ('compiler_self_build', 120)):
            row = rows[name]
            for sample in row['samples']:
                sample['elapsed_ms'] = elapsed
            row.update(median_ms=elapsed, p95_ms=elapsed, goal_met=False)
        with contextlib.redirect_stderr(io.StringIO()) as warnings:
            release_gate.validate_benchmarks(report, 'candidate')
        self.assertIn('glyf_warm: 6.000 ms (need <5 ms)', warnings.getvalue())
        self.assertIn('compiler_self_build: 120.000 ms (need <100 ms)', warnings.getvalue())
        self.assertEqual(warnings.getvalue().count('warning:'), 1)
        rows['glyf_warm']['goal_met'] = True
        with self.assertRaisesRegex(ValueError, 'inconsistent goal outcome'):
            release_gate.validate_benchmarks(report, 'candidate')
        del rows['glyf_warm']['goal_met']
        with contextlib.redirect_stderr(io.StringIO()):
            release_gate.validate_benchmarks(report, 'candidate')
        rows['glyf_warm']['goal_met'] = False
        for field, value, message in (('goal_ms', 99, 'inconsistent summary'),
                                      ('p95_ms', 119, 'inconsistent summary'),
                                      ('exec_verified', False, 'incomplete validation')):
            with self.subTest(field=field):
                row = rows['compiler_self_build']
                previous = row[field]
                row[field] = value
                with contextlib.redirect_stderr(io.StringIO()) as warnings:
                    with self.assertRaisesRegex(ValueError, message):
                        release_gate.validate_benchmarks(report, 'candidate')
                self.assertEqual(warnings.getvalue(), '')
                row[field] = previous
        rows['serve_warm_single_fn']['samples'][0]['counters']['proven'] = 0
        with self.assertRaisesRegex(ValueError, 'missing cached verdict'):
            release_gate.validate_benchmarks(report, 'candidate')

    def test_benchmark_timing_evidence_remains_strict(self):
        report = self.benchmark_report()
        sample = report['workloads'][0]['samples'][0]
        for value in (0, -1, float('nan'), float('inf'), True, '1'):
            with self.subTest(value=value):
                sample['elapsed_ms'] = value
                with self.assertRaisesRegex(ValueError, 'invalid timing'):
                    release_gate.validate_benchmarks(report, 'candidate')
        sample['elapsed_ms'] = 1
        for field, value, message in (('git_rev', 'other', 'wrong or dirty benchmark revision'),
                                      ('tracked_changes', True, 'wrong or dirty benchmark revision'),
                                      ('cpu', 'other', 'wrong reference host or profile'),
                                      ('runs', 29, 'at least 30 samples')):
            with self.subTest(field=field):
                previous = report['meta'][field]
                report['meta'][field] = value
                with self.assertRaisesRegex(ValueError, message):
                    release_gate.validate_benchmarks(report, 'candidate')
                report['meta'][field] = previous

    def test_unpacked_content_and_tar_metadata(self):
        a, b = self.root / 'a.tar.gz', self.root / 'b.tar.gz'
        self.tar(a, b'original')
        self.tar(b, b'changed!')
        first, second = self.root / 'a', self.root / 'b'
        first.mkdir(); second.mkdir()
        one = release.contents(a, first)
        two = release.contents(b, second)
        self.assertNotEqual(one, two)
        self.assertNotEqual(release.contents_digest(one), release.contents_digest(two))
        self.assertEqual((first / 'pkg/bin/tool').read_bytes(), b'original')
        self.assertEqual(one['pkg/bin/tool']['mode'], 0o755)

    def test_zip_embedded_checksum_rejection(self):
        path = self.root / 'windows.zip'
        with zipfile.ZipFile(path, 'w') as archive:
            archive.writestr('defogger.exe', b'MZ')
            archive.writestr('SHA256SUMS', b'wrong')
        destination = self.root / 'unpacked'
        destination.mkdir()
        entries = release.contents(path, destination)
        self.assertEqual(set(entries), {'defogger.exe', 'SHA256SUMS'})
        self.assertNotEqual(entries['SHA256SUMS']['sha256'], release.digest(b'MZ'))


if __name__ == '__main__':
    unittest.main()
