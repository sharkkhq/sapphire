"""Release-only evidence checks; benchmark timing targets are advisory."""

import hashlib
import json
import math
import statistics
import subprocess
import sys

from verify_release import archive_names, checksums, contents_digest, git


TARGETS = {
    'glyf_warm': 5, 'private_leaf_edit': 10, 'multi_mod_leaf_edit': 10,
    'serve_warm_single_fn': 5, 'glyf_clean': 25, 'compiler_self_build': 100,
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def validate_benchmarks(report, revision):
    meta = report['meta']
    require(meta['git_rev'] == revision and meta['tracked_changes'] is False, 'wrong or dirty benchmark revision')
    require(meta['cpu'] == 'AMD Ryzen 9 7950X 16-Core Processor' and meta['target'] == 'sysv_x64'
            and meta['os'].startswith('Linux ') and meta['profile'] == 'default', 'wrong reference host or profile')
    require(type(meta['runs']) is int and meta['runs'] >= 30, 'need at least 30 samples')
    rows = report['workloads']
    require(sorted(row['workload'] for row in rows) == sorted(TARGETS), 'expected all six workloads exactly once')
    misses = []
    for row in rows:
        name = row['workload']
        samples = row['samples']
        require(len(samples) == meta['runs'] and row['exec_verified'] is True, f'{name}: incomplete validation')
        times = []
        previous = None
        for sample in samples:
            elapsed = sample['elapsed_ms']
            require(type(elapsed) in (int, float) and math.isfinite(elapsed) and elapsed > 0, f'{name}: invalid timing')
            times.append(elapsed)
            counters = sample['counters']
            if name == 'serve_warm_single_fn':
                require(counters['diagnostic_hit'] is True and counters['ok'] is True and counters['proven'] == 1,
                        f'{name}: missing cached verdict')
                continue
            require(sample['emitted_bytes'] > 0 and counters['image_hit'] is (name == 'glyf_warm'),
                    f'{name}: wrong image cache state')
            if name in ('compiler_self_build', 'glyf_clean'):
                require(counters['status'] == 'cache disabled' and counters['encoded_fns'] > 0
                        and counters['reused_fns'] == 0, f'{name}: not a clean build')
            if name.endswith('_edit') and previous is not None:
                require(sample['exit_code'] != previous['exit_code'], f'{name}: stale output')
                if name == 'multi_mod_leaf_edit':
                    require(counters['fragment_hits'] > 0 and counters['leaf_span_bytes'] != previous['counters']['leaf_span_bytes'],
                            f'{name}: missing incremental size change')
            previous = sample
        median = statistics.median(times)
        require(row['goal_ms'] == TARGETS[name] and row['median_ms'] == median
                and row['p95_ms'] == sorted(times)[(95 * len(times) - 1) // 100], f'{name}: inconsistent summary')
        goal_met = median < TARGETS[name]
        if 'goal_met' in row:
            require(row['goal_met'] is goal_met, f'{name}: inconsistent goal outcome')
        if not goal_met:
            misses.append(f'{name}: {median:.3f} ms (need <{TARGETS[name]} ms)')
    if misses:
        print('warning: benchmark misses (advisory): ' + '; '.join(misses), file=sys.stderr)


def validate_assets(tag, assets):
    names = archive_names(tag)
    reports = ['PROVENANCE.json', 'QUALIFICATION.json', 'BENCHMARKS.json', 'SHA256SUMS', 'CONTENTS-SHA256SUMS']
    require(sorted(p.name for p in assets) == sorted(names + reports), 'expected six archives, checksums and all release reports')
    require(len({p.resolve().parent for p in assets}) == 1, 'assets must share a directory')
    directory = assets[0].resolve().parent
    revision = git('rev-parse', '--verify', 'refs/tags/' + tag + '^{commit}')
    require(revision == git('rev-parse', 'HEAD'), 'release checkout does not match tag')
    provenance, qualification, benchmarks = [json.loads((directory / n).read_bytes()) for n in reports[:3]]
    validate_benchmarks(benchmarks, revision)
    require(benchmarks['meta']['harness_sha256'] == file_digest_from_git(revision, 'tools/bench_milestone5.py'),
            'benchmark harness does not match tag')
    require(qualification['schema'] == 'sapphire-qualification/1' and qualification['qualified'] is True
            and qualification['source']['commit'] == revision and not qualification['diagnostic_options']
            and not qualification['failures'] and not qualification['missing'], 'missing or failed qualification')
    require(qualification['corpus']['ok'] is True and all(qualification['milestones'][str(i)]['pass'] is True
            for i in range(1, 9)), 'incomplete milestone or corpus evidence')
    require(qualification['artifacts']['sapphire']['sha256'] == benchmarks['meta']['sapphire_sha256'],
            'benchmark and qualification compiler hashes differ')
    require(provenance['status'] == 'passed' and provenance['version'] == tag and provenance['revision'] == revision,
            'package provenance does not match tag')
    require(all(provenance['smoke'][label]['status'] == 'passed' for label in ('linux-x86_64', 'linux-aarch64')),
            'required package execution missing')
    archive_hash = hashlib.sha256(subprocess.check_output(['git', 'archive', '--format=tar', revision])).hexdigest()
    require(provenance['source_archive_sha256'] == [archive_hash, archive_hash], 'source archives do not match tag')
    hashes = checksums(directory, names)
    contents = []
    for name in names:
        entry = provenance['archives'][name]
        require(entry['sha256'] == hashes[name] and entry['contents_sha256'] == contents_digest(entry['contents']),
                f'{name}: inconsistent provenance')
        contents.append(f"{entry['contents_sha256']}  {name}")
    require((directory / 'CONTENTS-SHA256SUMS').read_text().splitlines() == contents, 'wrong unpacked checksums')


def file_digest_from_git(revision, name):
    return hashlib.sha256(subprocess.check_output(['git', 'show', f'{revision}:{name}'])).hexdigest()
