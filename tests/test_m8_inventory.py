"""Regression tests for retired companion inventory."""
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import m8_inventory as inventory


class CompanionTest(unittest.TestCase):
    def test_retired_and_existing_companions(self):
        targets = inventory.companion_targets({
            'canonical_hydro_without_asm_sibling': ['std/retired.hydro'],
            'generated_hydro_companions': ['std/generated.asm'],
            'handwritten_asm_with_hydro_sibling': [{'path': 'std/wrapper.asm'}],
        })
        imports, mentions = inventory.companion_refs(Path('case.spec'), '''
// import "std/generated.asm"
preamble import "std/retired.asm" as old
ref_const include once "../std/generated.asm"
import "std/wrapper.asm"
''', targets)
        self.assertEqual(imports, [(3, 'std/retired.asm'), (4, 'std/generated.asm')])
        self.assertEqual(len(mentions), 3)

    def test_downstream_embedded_import_not_prose(self):
        root = Path(__file__).parent
        text = '''source = """
import "std/retired.asm" as old
"""
expected = "std/retired.asm"
'''
        with patch.object(inventory, 'DOWNSTREAM_ROOT', root.parent), \
             patch.object(inventory, 'DOWNSTREAM_PROJECTS', [root.name]), \
             patch.object(inventory, '_iter_files', return_value=[Path(__file__)]), \
             patch.object(Path, 'read_text', return_value=text):
            project, = inventory.scan_downstream_projects({'std/retired.asm'})
        refs = project['sapphire_std_generated_refs']
        self.assertEqual(refs['direct_import_count'], 1)
        self.assertEqual(refs['consumer_files'][0]['imports'], [(2, 'std/retired.asm')])
        self.assertEqual(refs['consumer_files'][0]['ref_count'], 2)


if __name__ == '__main__':
    unittest.main()
