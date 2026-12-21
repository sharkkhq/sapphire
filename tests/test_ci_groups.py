"""Check the hosted matrix against the full local check tier."""

from collections import Counter
from pathlib import Path
import sys

import yaml

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import run_suites as runner

workflow = yaml.safe_load((ROOT / ".github/workflows/ci.yml").read_text())
groups = workflow["jobs"]["linux"]["strategy"]["matrix"]["group"]
assert Counter(groups) == Counter(runner.CI_GROUPS), groups

suites = runner._check_suites(difftest_jobs=2)
expected = Counter(s.name for s in suites)
assert all(count == 1 for count in expected.values()), "duplicate suite names"
expected["test-defogger-ct"] = len(runner.CT_GROUPS)
actual = Counter()
for group in groups:
    selected = runner._ci_suites(suites, group)
    assert selected, f"empty group: {group}"
    actual.update(s.name for s in selected)
    print(f"{group}: suites={len(selected)}")
assert actual == expected, f"missing: {expected - actual}; duplicated: {actual - expected}"
print(f"All {len(suites)} check suites accounted for")
