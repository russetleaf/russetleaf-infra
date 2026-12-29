# This program is licensed under the terms of the GNU General Public License v3.0.
"""Tests for the repo's own Checkov policies in .checkov/, run on the fixtures in tests/checkov/.

Each fixture names its blocks pass_* or fail_*; a block named neither must pass. Checkov
comes from .mise.toml (mise install), as in pre-commit and CI.
"""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
REGION_CHECKS = "CKV_RL_2,CKV_RL_3"


def checkov(*args, env=None):
    """Run Checkov with the repo's policies and return its JSON report as a list of reports.

    It runs from the folder above the repo, so it does not read the repo's .checkov.yaml,
    whose skip-path leaves the fixtures out; without --quiet, so passed checks are listed.
    """
    command = ["checkov", "--external-checks-dir", str(REPO / ".checkov"), "--check", REGION_CHECKS,
               "--skip-download", "-o", "json", *args]
    result = subprocess.run(command, capture_output=True, text=True, env=env, cwd=REPO.parent,
                            check=False)
    report = json.loads(result.stdout)
    return report if isinstance(report, list) else [report]


def results(reports):
    """The (resource, file) pairs that passed and failed, from Checkov's reports."""
    passed, failed = set(), set()
    for report in reports:
        for check in report.get("results", {}).get("passed_checks", []):
            passed.add((check["resource"], check["file_path"]))
        for check in report.get("results", {}).get("failed_checks", []):
            failed.add((check["resource"], check["file_path"]))
    return passed, failed


@unittest.skipUnless(shutil.which("checkov"), "checkov is not installed (mise install)")
class AwsRegion(unittest.TestCase):
    """CKV_RL_2 and CKV_RL_3: us-east-1, and us-west-2 only in the roots allowed it."""

    @classmethod
    def setUpClass(cls):
        reports = checkov("--framework", "terraform", "-d", str(REPO / "tests/checkov/aws_region"))
        cls.passed, cls.failed = results(reports)

    def test_every_block_was_checked(self):
        # Seven provider blocks and seven resources with a result in the two fixture
        # roots, besides the one unknown_* resource
        self.assertEqual(len(self.passed) + len(self.failed), 14)

    def test_unresolved_resource_region_has_no_result(self):
        checked = {resource for resource, _ in self.passed | self.failed}
        self.assertNotIn("aws_sns_topic.unknown_variable_argument", checked)

    def test_unresolved_provider_region_fails(self):
        self.assertIn(("aws.fail_variable", "/envs/aws/main.tf"), self.failed)

    def test_fail_blocks_fail(self):
        for resource, path in self.passed:
            self.assertNotIn("fail_", resource, f"{resource} in {path} passed")

    def test_pass_blocks_pass(self):
        for resource, path in self.failed:
            self.assertFalse(resource.startswith("aws.default") or "pass_" in resource,
                             f"{resource} in {path} failed")
            self.assertIn("fail_", resource, f"{resource} in {path} failed")

    def test_west_fails_outside_west_roots(self):
        self.assertIn(("aws_sns_topic.fail_west_argument", "/envs/aws/main.tf"), self.failed)
        self.assertIn(("aws.fail_west", "/envs/aws/main.tf"), self.failed)

    def test_west_passes_in_dr(self):
        self.assertIn(("aws_sns_topic.pass_west_argument", "/envs/dr/main.tf"), self.passed)

    def test_provider_without_region_fails(self):
        self.assertIn(("aws.fail_unset", "/envs/aws/main.tf"), self.failed)


def plan_json(region):
    """A saved plan's JSON with one SNS topic in the given Region."""
    values = {"name": "rl-fixture-topic", "region": region, "kms_master_key_id": "alias/rl-fixture"}
    return {
        "format_version": "1.2",
        "terraform_version": "1.13.13",
        "planned_values": {"root_module": {"resources": [{
            "address": "aws_sns_topic.this", "mode": "managed", "type": "aws_sns_topic",
            "name": "this", "provider_name": "registry.opentofu.org/hashicorp/aws",
            "schema_version": 0, "values": values,
        }]}},
        "resource_changes": [{
            "address": "aws_sns_topic.this", "mode": "managed", "type": "aws_sns_topic",
            "name": "this", "provider_name": "registry.opentofu.org/hashicorp/aws",
            "change": {"actions": ["create"], "before": None, "after": values, "after_unknown": {}},
        }],
        "configuration": {"root_module": {}},
    }


@unittest.skipUnless(shutil.which("checkov"), "checkov is not installed (mise install)")
class AwsRegionPlan(unittest.TestCase):
    """On a saved plan, the root comes from RL_CHECKOV_ROOT."""

    def scan(self, region, root):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "plan.json"
            path.write_text(json.dumps(plan_json(region)), encoding="utf-8")
            env = dict(os.environ)
            env.pop("RL_CHECKOV_ROOT", None)
            if root:
                env["RL_CHECKOV_ROOT"] = root
            return results(checkov("--framework", "terraform_plan", "-f", str(path), env=env))

    def test_west_plan_fails_without_root(self):
        passed, failed = self.scan("us-west-2", None)
        self.assertEqual([r for r, _ in failed], ["aws_sns_topic.this"])
        self.assertEqual(passed, set())

    def test_west_plan_passes_in_dr(self):
        passed, failed = self.scan("us-west-2", "envs/dr")
        self.assertEqual([r for r, _ in passed], ["aws_sns_topic.this"])
        self.assertEqual(failed, set())

    def test_east_plan_passes(self):
        passed, failed = self.scan("us-east-1", "envs/aws")
        self.assertEqual([r for r, _ in passed], ["aws_sns_topic.this"])
        self.assertEqual(failed, set())


if __name__ == "__main__":
    unittest.main()
