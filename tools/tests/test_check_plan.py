# This program is licensed under the terms of the GNU General Public License v3.0.
"""Tests for tools/check_plan.py, with sample plans and a mocked AWS CLI."""
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import check_plan as cp  # noqa: E402

TAGS = {"Project": "russetleaf", "Site": "onprem", "Env": "prod", "ManagedBy": "opentofu"}


def change(address, rtype, after, before=None, actions=("create",)):
    return {"address": address, "type": rtype,
            "change": {"actions": list(actions), "before": before, "after": after}}


def plan(*changes):
    return {"resource_changes": list(changes)}


class Tags(unittest.TestCase):
    def test_tagged_resource_passes(self):
        p = plan(change("aws_s3_bucket.a", "aws_s3_bucket", {"tags_all": TAGS}))
        self.assertEqual(cp.tag_problems(p), [])

    def test_missing_tag_fails(self):
        p = plan(change("aws_s3_bucket.a", "aws_s3_bucket", {"tags_all": {"Project": "russetleaf"}}))
        self.assertEqual(cp.tag_problems(p), ["aws_s3_bucket.a: missing tags Site, Env"])

    def test_untagged_without_default_tags_fails(self):
        c = change("aws_s3_bucket.a", "aws_s3_bucket", {"bucket": "b", "tags": None})
        c["change"]["after_unknown"] = {"tags_all": True}
        self.assertEqual(cp.tag_problems(plan(c)), ["aws_s3_bucket.a: missing tags Project, Site, Env"])

    def test_own_tags_pass_when_tags_all_is_unknown(self):
        c = change("aws_s3_bucket.a", "aws_s3_bucket", {"bucket": "b", "tags": TAGS})
        c["change"]["after_unknown"] = {"tags_all": True}
        self.assertEqual(cp.tag_problems(plan(c)), [])

    def test_unknown_tags_all_with_default_tags_is_skipped(self):
        c = change("aws_s3_bucket.a", "aws_s3_bucket", {"bucket": "b", "tags": {"Name": "x"}})
        c["change"]["after_unknown"] = {"tags_all": True}
        p = plan(c)
        p["configuration"] = {"provider_config": {"aws": {"name": "aws", "expressions": {"default_tags": [{"tags": {}}]}}}}
        self.assertEqual(cp.tag_problems(p), [])

    def test_untaggable_and_other_providers_are_skipped(self):
        p = plan(change("aws_iam_role_policy.a", "aws_iam_role_policy", {"policy": "{}"}),
                 change("github_repository_ruleset.a", "github_repository_ruleset", {"tags_all": {}}))
        self.assertEqual(cp.tag_problems(p), [])

    def test_deletes_and_no_ops_are_skipped(self):
        p = plan(change("aws_s3_bucket.a", "aws_s3_bucket", None, actions=("delete",)),
                 change("aws_s3_bucket.b", "aws_s3_bucket", {"tags_all": {}}, actions=("no-op",)))
        self.assertEqual(cp.tag_problems(p), [])


class Regions(unittest.TestCase):
    def test_allowed_regions_pass(self):
        p = plan(change("aws_kms_key.a", "aws_kms_key", {"region": "us-west-2"}))
        self.assertEqual(cp.region_problems(p), [])

    def test_other_region_fails(self):
        p = plan(change("aws_kms_key.a", "aws_kms_key", {"region": "eu-west-1"}))
        self.assertEqual(cp.region_problems(p), ["aws_kms_key.a: Region eu-west-1 is not allowed"])


class Policies(unittest.TestCase):
    def setUp(self):
        self.calls = []

    def fake_aws(self, results):
        def run(args):
            self.calls.append(args[1])
            return results.get(args[1], {})
        return run

    def test_clean_policy_passes(self):
        p = plan(change("aws_kms_key.a", "aws_kms_key", {"policy": '{"Version":"2012-10-17"}'}))
        with mock.patch.object(cp, "aws", self.fake_aws({"check-no-public-access": {"result": "PASS"}})):
            self.assertEqual(cp.policy_problems(p, "us-east-1"), [])
        self.assertEqual(self.calls, ["validate-policy", "check-no-public-access"])

    def test_public_and_validation_findings_fail(self):
        p = plan(change("aws_s3_bucket_policy.a", "aws_s3_bucket_policy", {"policy": "{}"}))
        results = {"validate-policy": {"findings": [{"findingType": "SECURITY_WARNING", "issueCode": "X"},
                                                    {"findingType": "SUGGESTION", "issueCode": "Y"}]},
                   "check-no-public-access": {"result": "FAIL"}}
        with mock.patch.object(cp, "aws", self.fake_aws(results)):
            self.assertEqual(cp.policy_problems(p, "us-east-1"),
                             ["aws_s3_bucket_policy.a: SECURITY_WARNING X",
                              "aws_s3_bucket_policy.a: the policy grants public access"])

    def test_changed_policy_checks_new_access(self):
        p = plan(change("aws_iam_role_policy.a", "aws_iam_role_policy", {"policy": "new"},
                        before={"policy": "old"}, actions=("update",)))
        with mock.patch.object(cp, "aws", self.fake_aws({"check-no-new-access": {"result": "FAIL"}})):
            self.assertEqual(cp.policy_problems(p, "us-east-1"), ["aws_iam_role_policy.a: the policy grants new access"])
        self.assertEqual(self.calls, ["validate-policy", "check-no-new-access"])


class Main(unittest.TestCase):
    def test_exit_codes(self):
        with tempfile.TemporaryDirectory() as d:
            good = Path(d, "good.json")
            good.write_text(json.dumps(plan(change("aws_s3_bucket.a", "aws_s3_bucket", {"tags_all": TAGS}))))
            bad = Path(d, "bad.json")
            bad.write_text(json.dumps(plan(change("aws_s3_bucket.a", "aws_s3_bucket", {"tags_all": {}}))))
            with mock.patch("sys.stdout"):
                self.assertEqual(cp.main(["--no-aws", str(good)]), 0)
                self.assertEqual(cp.main(["--no-aws", str(bad)]), 1)


if __name__ == "__main__":
    unittest.main()
