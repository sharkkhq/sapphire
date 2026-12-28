"""Exercise the release gate with missing and misleading successful compiler reports."""
from pathlib import Path
import json
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
import qualify_corpus as corpus


class CorpusTest(unittest.TestCase):
    def setUp(self):
        def inspect(*args):
            return json.loads(subprocess.check_output([
                './sapphire', *args, '--json', '-t', 'sysv_x64', corpus.FIXTURES / 'pair.hydro'
            ], cwd=ROOT))

        self.cost = inspect('inspect', 'cost')
        self.contracts = inspect('check', '--contracts')
        self.proof = inspect('check', '--prove')
        self.verify()

    def verify(self):
        corpus.verify_typed('sysv_x64', 'pair', self.cost, self.contracts, self.proof)

    def test_missing_contract_despite_summary(self):
        self.contracts['contracts'].pop()
        with self.assertRaisesRegex(ValueError, 'routine set'):
            self.verify()

    def test_bounded_proof_despite_ok(self):
        self.proof['routines'][0]['boundary'] = 'bounded'
        with self.assertRaisesRegex(ValueError, 'boundary'):
            self.verify()

    def test_spill_regression_despite_proven_budget(self):
        self.cost['routines'][0]['spills'] += 1
        with self.assertRaisesRegex(ValueError, 'cost changed'):
            self.verify()


if __name__ == '__main__':
    unittest.main()
