#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Tests for this repository's merge-gate paths list, `.github/merge-gate-paths.txt`.

The list (merge-gate decision 6, option A) is read through the matcher of
tools/check_merge_gate.py, so these tests check what the gate itself will decide: every path is
production except the documentation folder and Markdown files.
"""
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
import check_merge_gate as gate  # noqa: E402

PATTERNS = gate.read_patterns((ROOT / '.github' / 'merge-gate-paths.txt').read_text())


def production(path):
    return bool(gate.production_paths([path], PATTERNS))


class PathsListTest(unittest.TestCase):

    def test_code_and_manifests_are_production(self):
        for path in ('envs/x/main.tf', 'tools/a.py', 'apps/x/values.yaml',
                     'platform/x/kustomization.yaml', '.github/workflows/ci.yml',
                     'renovate.json'):
            with self.subTest(path=path):
                self.assertTrue(production(path))

    def test_the_list_itself_is_production(self):
        self.assertTrue(production('.github/merge-gate-paths.txt'))

    def test_documents_are_not_production(self):
        for path in ('docs/a.md', 'docs/diagram.png', 'README.md', 'AGENTS.md',
                     'platform/x/README.md'):
            with self.subTest(path=path):
                self.assertFalse(production(path))


if __name__ == '__main__':
    unittest.main()
