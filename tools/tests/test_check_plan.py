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
        self.args = []

    def fake_aws(self, results):
        def run(args):
            self.calls.append(args[1])
            self.args.append(args)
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


    def validate_args(self):
        return next(a for a in self.args if a[1] == "validate-policy")

    def test_trust_policy_validated_as_assume_role_policy(self):
        p = plan(change("aws_iam_role.a", "aws_iam_role", {"assume_role_policy": "{}"}))
        with mock.patch.object(cp, "aws", self.fake_aws({})):
            cp.policy_problems(p, "us-east-1")
        args = self.validate_args()
        self.assertEqual(args[args.index("--validate-policy-resource-type") + 1],
                         "AWS::IAM::AssumeRolePolicyDocument")
        self.assertEqual(args[args.index("--policy-type") + 1], "RESOURCE_POLICY")

    def test_bucket_policy_validated_as_s3_bucket(self):
        p = plan(change("aws_s3_bucket_policy.a", "aws_s3_bucket_policy", {"policy": "{}"}))
        with mock.patch.object(cp, "aws", self.fake_aws({})):
            cp.policy_problems(p, "us-east-1")
        args = self.validate_args()
        self.assertEqual(args[args.index("--validate-policy-resource-type") + 1], "AWS::S3::Bucket")

    def test_other_resource_policies_have_no_validate_resource_type(self):
        p = plan(change("aws_kms_key.a", "aws_kms_key", {"policy": "{}"}))
        with mock.patch.object(cp, "aws", self.fake_aws({})):
            cp.policy_problems(p, "us-east-1")
        self.assertNotIn("--validate-policy-resource-type", self.validate_args())

    def test_event_bus_policy_validated_as_resource_policy(self):
        p = plan(change("aws_cloudwatch_event_bus_policy.a", "aws_cloudwatch_event_bus_policy",
                        {"policy": "new"}, before={"policy": "old"}, actions=("update",)))
        results = {"validate-policy": {"findings": [{"findingType": "ERROR", "issueCode": "E"}]}}
        with mock.patch.object(cp, "aws", self.fake_aws(results)):
            self.assertEqual(cp.policy_problems(p, "us-east-1"),
                             ["aws_cloudwatch_event_bus_policy.a: ERROR E"])
        self.assertEqual(self.calls, ["validate-policy", "check-no-new-access"])
        args = self.validate_args()
        self.assertEqual(args[args.index("--policy-type") + 1], "RESOURCE_POLICY")
        self.assertNotIn("--validate-policy-resource-type", args)

    def test_service_and_resource_control_policies_validated_by_type(self):
        for org_type in ("SERVICE_CONTROL_POLICY", "RESOURCE_CONTROL_POLICY"):
            with self.subTest(org_type=org_type):
                self.calls, self.args = [], []
                p = plan(change("aws_organizations_policy.a", "aws_organizations_policy",
                                {"type": org_type, "content": "new"},
                                before={"type": org_type, "content": "old"}, actions=("update",)))
                results = {"validate-policy": {"findings": [{"findingType": "SECURITY_WARNING", "issueCode": "S"}]}}
                with mock.patch.object(cp, "aws", self.fake_aws(results)):
                    self.assertEqual(cp.policy_problems(p, "us-east-1"),
                                     ["aws_organizations_policy.a: SECURITY_WARNING S"])
                # check-no-new-access takes only identity and resource policies
                self.assertEqual(self.calls, ["validate-policy"])
                args = self.validate_args()
                self.assertEqual(args[args.index("--policy-type") + 1], org_type)
                self.assertEqual(args[args.index("--policy-document") + 1], "new")
                self.assertNotIn("--validate-policy-resource-type", args)

    def test_other_organizations_policy_types_are_skipped_with_a_note(self):
        for org_type in ("TAG_POLICY", "BACKUP_POLICY", "DECLARATIVE_POLICY_EC2", "GUARDDUTY_POLICY",
                         "CHATBOT_POLICY", "S3_POLICY"):
            with self.subTest(org_type=org_type):
                self.calls = []
                p = plan(change("aws_organizations_policy.a", "aws_organizations_policy",
                                {"type": org_type, "content": "{}"}))
                with mock.patch.object(cp, "aws", self.fake_aws({})), \
                        mock.patch("builtins.print") as printed:
                    self.assertEqual(cp.policy_problems(p, "us-east-1"), [])
                self.assertEqual(self.calls, [])
                printed.assert_called_once_with(
                    f"note: aws_organizations_policy.a: {org_type} policies are not checked by Access Analyzer; skipped")

    def test_policy_unknown_until_apply_is_a_problem(self):
        cases = [("aws_iam_role_policy.a", "aws_iam_role_policy", {}, {"policy": True}),
                 ("aws_iam_role.a", "aws_iam_role", {}, {"assume_role_policy": True}),
                 ("aws_organizations_policy.a", "aws_organizations_policy",
                  {"type": "SERVICE_CONTROL_POLICY"}, {"content": True}),
                 ("aws_organizations_resource_policy.a", "aws_organizations_resource_policy", {},
                  {"content": True})]
        for address, rtype, after, unknown in cases:
            with self.subTest(address=address):
                self.calls = []
                c = change(address, rtype, after)
                c["change"]["after_unknown"] = unknown
                with mock.patch.object(cp, "aws", self.fake_aws({})):
                    self.assertEqual(cp.policy_problems(plan(c), "us-east-1"),
                                     [f"{address}: policy unknown until apply: not checked"])
                self.assertEqual(self.calls, [])

    def test_allowed_unknown_policy_is_printed_not_counted(self):
        c = change("aws_kms_key.db_backups", "aws_kms_key", {})
        c["change"]["after_unknown"] = {"policy": True}
        other = change("aws_iam_role_policy.a", "aws_iam_role_policy", {})
        other["change"]["after_unknown"] = {"policy": True}
        p = {"resource_changes": [c, other]}
        with mock.patch.object(cp, "aws", self.fake_aws({})), \
                mock.patch("builtins.print") as printed:
            self.assertEqual(cp.policy_problems(p, "us-east-1", ["aws_kms_key.db_backups"]),
                             ["aws_iam_role_policy.a: policy unknown until apply: not checked"])
        printed.assert_called_once_with("allowed unknown: aws_kms_key.db_backups (check after apply)")
        self.assertEqual(self.calls, [])

    def test_organizations_policy_type_unknown_until_apply_is_a_problem(self):
        c = change("aws_organizations_policy.b", "aws_organizations_policy", {"content": "{}"})
        c["change"]["after_unknown"] = {"type": True}
        with mock.patch.object(cp, "aws", self.fake_aws({})):
            self.assertEqual(cp.policy_problems(plan(c), "us-east-1"),
                             ["aws_organizations_policy.b: policy type unknown until apply: not checked"])
        self.assertEqual(self.calls, [])

    def test_organizations_resource_policy_is_validated_as_a_resource_policy(self):
        p = plan(change("aws_organizations_resource_policy.a", "aws_organizations_resource_policy",
                        {"content": "new"}, before={"content": "old"}, actions=("update",)))
        with mock.patch.object(cp, "aws", self.fake_aws({})):
            self.assertEqual(cp.policy_problems(p, "us-east-1"), [])
        self.assertEqual(self.calls[0], "validate-policy")
        args = self.validate_args()
        self.assertEqual(args[args.index("--policy-type") + 1], "RESOURCE_POLICY")
        self.assertEqual(args[args.index("--policy-document") + 1], "new")
        self.assertNotIn("--validate-policy-resource-type", args)

    def test_other_unknown_attributes_do_not_stop_the_check(self):
        c = change("aws_iam_role.a", "aws_iam_role", {"assume_role_policy": "{}"})
        c["change"]["after_unknown"] = {"arn": True, "id": True}
        with mock.patch.object(cp, "aws", self.fake_aws({})):
            self.assertEqual(cp.policy_problems(plan(c), "us-east-1"), [])
        self.assertEqual(self.calls, ["validate-policy", "check-no-public-access"])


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

    def test_unknown_policy_is_counted(self):
        c = change("aws_iam_role_policy.a", "aws_iam_role_policy", {})
        c["change"]["after_unknown"] = {"policy": True}
        with tempfile.TemporaryDirectory() as d:
            path = Path(d, "plan.json")
            path.write_text(json.dumps(plan(c)))
            with mock.patch.object(cp, "aws", lambda args: {}), mock.patch("builtins.print") as printed:
                self.assertEqual(cp.main([str(path)]), 1)
        printed.assert_any_call("aws_iam_role_policy.a: policy unknown until apply: not checked")
        printed.assert_any_call("1 problem(s)")

    def test_allow_unknown_flag(self):
        c = change("aws_kms_key.db_backups", "aws_kms_key", {})
        c["change"]["after_unknown"] = {"policy": True}
        with tempfile.TemporaryDirectory() as d:
            path = Path(d, "plan.json")
            path.write_text(json.dumps(plan(c)))
            with mock.patch.object(cp, "aws", lambda args: {}), mock.patch("builtins.print") as printed:
                self.assertEqual(cp.main(["--allow-unknown", "aws_kms_key.db_backups", str(path)]), 0)
        printed.assert_any_call("allowed unknown: aws_kms_key.db_backups (check after apply)")
        printed.assert_any_call("0 problem(s)")


if __name__ == "__main__":
    unittest.main()
