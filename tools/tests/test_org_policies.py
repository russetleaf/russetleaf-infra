# This program is licensed under the terms of the GNU General Public License v3.0.
"""Static tests of envs/org's Region SCPs (Phase 2 step 1.2, decision 1 A).

RestrictRegionsBedrockProfile must be RestrictRegions with exactly one added
condition, ArnNotLikeIfExists on bedrock:InferenceProfileArn for the United States
profile us.anthropic.claude-haiku-5-5 in us-east-1, and must stay on Policy Staging
only. A small evaluator of the deny statement checks the cases the policy test in
russetleaf-policy-test then checks live. It models only the two condition operators
the statement uses, as IAM documents them: every condition in a statement must
match for it to apply, and an ...IfExists operator matches when the key is absent.
"""
import copy
import fnmatch
import json
import re
import unittest
from pathlib import Path

ORG = Path(__file__).resolve().parent.parent.parent / "envs" / "org"
POLICIES = ORG / "policies"
PROFILE_ARN = "arn:aws:bedrock:us-east-1:*:inference-profile/us.anthropic.claude-haiku-5-5"
ALLOWED_REGIONS = ["us-east-1", "us-west-2"]
SCP_LIMIT = 10240  # AWS's limit on an SCP's characters


def load(name):
    return json.loads((POLICIES / name).read_text())


def statement(policy, sid):
    return next(s for s in policy["Statement"] if s["Sid"] == sid)


def denies(stmt, action, context):
    """Whether a Deny statement with NotAction and these conditions denies a request."""
    service_action = action.lower()
    for pattern in stmt["NotAction"]:
        if fnmatch.fnmatchcase(service_action, pattern.lower()):
            return False
    for operator, keys in stmt["Condition"].items():
        for key, values in keys.items():
            values = values if isinstance(values, list) else [values]
            present = key in context
            if operator == "StringNotEquals":
                matched = present and context[key] not in values
            elif operator == "ArnNotLikeIfExists":
                matched = (not present) or not any(
                    fnmatch.fnmatchcase(context[key], v) for v in values)
            else:
                raise AssertionError(f"operator not modelled: {operator}")
            if not matched:
                return False
    return True


class BedrockProfileException(unittest.TestCase):
    def setUp(self):
        self.base = load("scp-restrict-regions.json")
        self.new = load("scp-restrict-regions-bedrock-profile.json")
        self.stmt = statement(self.new, "DenyOutsideAllowedRegions")

    def test_only_the_condition_is_added(self):
        expected = copy.deepcopy(self.base)
        statement(expected, "DenyOutsideAllowedRegions")["Condition"]["ArnNotLikeIfExists"] = {
            "bedrock:InferenceProfileArn": PROFILE_ARN}
        self.assertEqual(self.new, expected)

    def test_region_list_unchanged(self):
        self.assertEqual(
            self.stmt["Condition"]["StringNotEquals"]["aws:RequestedRegion"], ALLOWED_REGIONS)

    def test_no_account_id_in_the_repo(self):
        text = (POLICIES / "scp-restrict-regions-bedrock-profile.json").read_text()
        self.assertIsNone(re.search(r"\b\d{12}\b", text))

    def test_fits_the_scp_limit(self):
        self.assertLess(len(json.dumps(self.new, separators=(",", ":"))), SCP_LIMIT)

    def test_exempted_profile_routed_to_us_east_2_is_allowed(self):
        self.assertFalse(denies(self.stmt, "bedrock:InvokeModel", {
            "aws:RequestedRegion": "us-east-2",
            "bedrock:InferenceProfileArn":
                "arn:aws:bedrock:us-east-1:111122223333:inference-profile/us.anthropic.claude-haiku-5-5"}))

    def test_request_without_the_key_in_us_east_2_is_denied(self):
        self.assertTrue(denies(self.stmt, "sqs:ListQueues", {"aws:RequestedRegion": "us-east-2"}))
        self.assertTrue(denies(self.stmt, "bedrock:InvokeModel", {"aws:RequestedRegion": "us-east-2"}))

    def test_other_profile_in_us_east_2_is_denied(self):
        for profile in ("us.anthropic.claude-haiku-4-5-20251001-v1:0",
                        "us.anthropic.claude-haiku-5-5-extra",
                        "global.anthropic.claude-haiku-5-5",
                        "us.amazon.nova-lite-v1:0"):
            with self.subTest(profile=profile):
                self.assertTrue(denies(self.stmt, "bedrock:InvokeModel", {
                    "aws:RequestedRegion": "us-east-2",
                    "bedrock:InferenceProfileArn":
                        f"arn:aws:bedrock:us-east-1:111122223333:inference-profile/{profile}"}))

    def test_same_profile_from_another_source_region_is_denied(self):
        self.assertTrue(denies(self.stmt, "bedrock:InvokeModel", {
            "aws:RequestedRegion": "us-east-2",
            "bedrock:InferenceProfileArn":
                "arn:aws:bedrock:us-east-2:111122223333:inference-profile/us.anthropic.claude-haiku-5-5"}))

    def test_allowed_regions_still_allowed(self):
        for region in ALLOWED_REGIONS:
            with self.subTest(region=region):
                self.assertFalse(denies(self.stmt, "sqs:ListQueues", {"aws:RequestedRegion": region}))

    def test_base_policy_denies_the_routed_call(self):
        base = statement(self.base, "DenyOutsideAllowedRegions")
        self.assertTrue(denies(base, "bedrock:InvokeModel", {
            "aws:RequestedRegion": "us-east-2",
            "bedrock:InferenceProfileArn":
                "arn:aws:bedrock:us-east-1:111122223333:inference-profile/us.anthropic.claude-haiku-5-5"}))


class StagingOnly(unittest.TestCase):
    """The new SCP replaces RestrictRegions on Policy Staging and stays off the real OUs."""

    def test_new_scp_declared(self):
        self.assertIn('file        = "scp-restrict-regions-bedrock-profile.json"',
                      (ORG / "scps.tf").read_text())

    def test_restrict_regions_replaced_on_policy_staging(self):
        self.assertRegex((ORG / "scps.tf").read_text(),
                         r'scps_replaced_on_policy_staging\s*=\s*\["restrict_regions"\]')

    def test_new_scp_kept_off_the_real_ous(self):
        self.assertRegex((ORG / "rollout.tf").read_text(),
                         r'scps_in_policy_staging_only\s*=\s*\["restrict_regions_bedrock_profile"\]')


if __name__ == "__main__":
    unittest.main()
