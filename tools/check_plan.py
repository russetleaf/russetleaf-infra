#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Check an OpenTofu plan's JSON before it is applied (Phase 1 step 2.4 spec).

Reads `tofu show -json -plan=<file>` output and fails (exit 1) on:
  - an AWS resource created or updated without the tags Project, Site and Env in
    `tags_all`, or in its own `tags` when `tags_all` is unknown until the apply (no
    `default_tags`); resource types without tags are skipped
  - an AWS resource outside us-east-1 and us-west-2, the Regions the SCPs allow
  - a policy in the plan that IAM Access Analyzer's `validate-policy` reports an
    ERROR or SECURITY_WARNING for (with `--validate-policy-resource-type` for the
    resource types it names); that `check-no-public-access` reports as public, for
    the resource types it supports; or that `check-no-new-access` reports as
    granting more than the policy it replaces (new cross-account access included),
    for the identity and resource policies it takes
  - a policy whose document is unknown until the apply (listed in the plan's
    `after_unknown`), or an Organizations policy whose `type` is, since it cannot be
    checked: each one counts as a problem, so `0 problem(s)` never hides an
    unchecked policy, unless its resource address is named with
    `--allow-unknown <address>` (repeatable): it is then printed as
    `allowed unknown: <address> (check after apply)` and not counted, and the
    procedure checks the applied policy right after the apply (`get-key-policy` or
    `get-policy`, then `validate-policy`), since Access Analyzer can only validate a
    known document (decision log, 2026-12-27)

Organizations policies (`aws_organizations_policy`) are validated as service
control policies or resource control policies by their `type`; the other types
(tag, backup, declarative, GuardDuty and chat policies, for example) are not
policy languages Access Analyzer validates, so they are skipped with a note.
The Organizations delegation policy (`aws_organizations_resource_policy`) is
validated as a resource policy.

The Access Analyzer checks call the AWS CLI with the caller's credentials (the plan
role in CI, the operator's profile on the workstation); `--no-aws` skips them. The
plan JSON holds sensitive values in clear, so it is read from a file the caller
deletes, and nothing from it but resource addresses is printed.

Usage: tools/check_plan.py [--no-aws] [--region REGION] [--allow-unknown ADDRESS ...] <plan.json>
"""
import argparse
import json
import subprocess
import sys

REQUIRED_TAGS = ("Project", "Site", "Env")
ALLOWED_REGIONS = {"us-east-1", "us-west-2"}

# Policy attributes by resource type: (attribute, Access Analyzer policy type,
# validate-policy resource type or None, check-no-public-access resource type or
# None). `--validate-policy-resource-type` takes only AWS::S3::Bucket,
# AWS::S3::AccessPoint, AWS::S3::MultiRegionAccessPoint,
# AWS::S3ObjectLambda::AccessPoint, AWS::IAM::AssumeRolePolicyDocument and
# AWS::DynamoDB::Table; for the others the checks for all resource policies run
POLICIES = {
    "aws_iam_policy": ("policy", "IDENTITY_POLICY", None, None),
    "aws_iam_role_policy": ("policy", "IDENTITY_POLICY", None, None),
    "aws_iam_group_policy": ("policy", "IDENTITY_POLICY", None, None),
    "aws_iam_role": ("assume_role_policy", "RESOURCE_POLICY", "AWS::IAM::AssumeRolePolicyDocument",
                     "AWS::IAM::AssumeRolePolicyDocument"),
    "aws_s3_bucket_policy": ("policy", "RESOURCE_POLICY", "AWS::S3::Bucket", "AWS::S3::Bucket"),
    "aws_kms_key": ("policy", "RESOURCE_POLICY", None, "AWS::KMS::Key"),
    "aws_secretsmanager_secret_policy": ("policy", "RESOURCE_POLICY", None, "AWS::SecretsManager::Secret"),
    "aws_sns_topic_policy": ("policy", "RESOURCE_POLICY", None, "AWS::SNS::Topic"),
    "aws_sqs_queue_policy": ("policy", "RESOURCE_POLICY", None, "AWS::SQS::Queue"),
    "aws_cloudwatch_event_bus_policy": ("policy", "RESOURCE_POLICY", None, None),
    # The Organizations delegation policy (envs/org)
    "aws_organizations_resource_policy": ("content", "RESOURCE_POLICY", None, None),
}

# aws_organizations_policy: its `type` gives the Access Analyzer policy type
ORGANIZATIONS_POLICY_TYPES = {
    "SERVICE_CONTROL_POLICY": "SERVICE_CONTROL_POLICY",
    "RESOURCE_CONTROL_POLICY": "RESOURCE_CONTROL_POLICY",
}

# The policy types check-no-new-access takes
NEW_ACCESS_POLICY_TYPES = {"IDENTITY_POLICY", "RESOURCE_POLICY"}


def changed(plan):
    """Yield (address, type, before, after) for resources created or updated."""
    for rc in plan.get("resource_changes", []):
        actions = rc.get("change", {}).get("actions", [])
        if "create" in actions or "update" in actions:
            yield rc["address"], rc["type"], rc["change"].get("before"), rc["change"].get("after") or {}


def is_aws(rc_type):
    return rc_type.startswith("aws_")


def has_default_tags(plan):
    """Whether any AWS provider configuration in the plan sets default_tags."""
    configs = plan.get("configuration", {}).get("provider_config", {}).values()
    return any(c.get("name") == "aws" and c.get("expressions", {}).get("default_tags") for c in configs)


def tag_problems(plan):
    out = []
    for rc in plan.get("resource_changes", []):
        change = rc.get("change", {})
        actions = change.get("actions", [])
        if not is_aws(rc["type"]) or not ("create" in actions or "update" in actions):
            continue
        address, after = rc["address"], change.get("after") or {}
        if "tags_all" in after:
            tags = after.get("tags_all") or {}
        elif (change.get("after_unknown") or {}).get("tags_all") and not has_default_tags(plan):
            # With no default_tags, an untagged resource's tags_all stays unknown
            # until the apply: only its own tags can be checked. Where default_tags
            # are set, tags_all is unknown only when a tag's value is, and the
            # default tags still apply
            tags = after.get("tags") or {}
        else:
            continue
        missing = [t for t in REQUIRED_TAGS if not tags.get(t)]
        if missing:
            out.append(f"{address}: missing tags {', '.join(missing)}")
    return out


def region_problems(plan):
    out = []
    for address, rtype, _, after in changed(plan):
        region = after.get("region") if is_aws(rtype) else None
        if region and region not in ALLOWED_REGIONS:
            out.append(f"{address}: Region {region} is not allowed")
    return out


def aws(args):
    """Run an AWS CLI command and return its JSON output."""
    result = subprocess.run(["aws", *args, "--output", "json"], capture_output=True, text=True, check=False)
    if result.returncode != 0:
        raise RuntimeError(result.stderr.strip() or f"aws {args[0]} failed")
    return json.loads(result.stdout or "{}")


def policy_spec(address, rtype, after, unknown):
    """Return (attribute, policy type, validate type, public type) or None to skip."""
    if rtype != "aws_organizations_policy":
        return POLICIES.get(rtype)
    org_type = after.get("type")
    if unknown.get("type"):
        return ("content", None, None, None)
    policy_type = ORGANIZATIONS_POLICY_TYPES.get(org_type)
    if not policy_type:
        print(f"note: {address}: {org_type} policies are not checked by Access Analyzer; skipped")
        return None
    return ("content", policy_type, None, None)


def policy_problems(plan, region, allow_unknown=()):
    out = []
    for rc in plan.get("resource_changes", []):
        change = rc.get("change", {})
        actions = change.get("actions", [])
        if "create" not in actions and "update" not in actions:
            continue
        address, rtype = rc["address"], rc["type"]
        before, after = change.get("before"), change.get("after") or {}
        unknown = change.get("after_unknown") or {}
        spec = policy_spec(address, rtype, after, unknown)
        if not spec:
            continue
        attr, policy_type, validate_type, public_type = spec
        if policy_type is None:
            # An Organizations policy whose `type` is unknown: its Access Analyzer
            # policy type cannot be chosen
            out.append(f"{address}: policy type unknown until apply: not checked")
            continue
        if unknown.get(attr):
            if address in allow_unknown:
                print(f"allowed unknown: {address} (check after apply)")
            else:
                out.append(f"{address}: policy unknown until apply: not checked")
            continue
        document = after.get(attr)
        if not document:
            continue
        args = ["accessanalyzer", "validate-policy", "--region", region,
                "--policy-type", policy_type, "--policy-document", document]
        if validate_type:
            args += ["--validate-policy-resource-type", validate_type]
        found = aws(args)
        for f in found.get("findings", []):
            if f.get("findingType") in ("ERROR", "SECURITY_WARNING"):
                out.append(f"{address}: {f['findingType']} {f.get('issueCode')}")
        if public_type:
            result = aws(["accessanalyzer", "check-no-public-access", "--region", region,
                          "--policy-document", document, "--resource-type", public_type])
            if result.get("result") == "FAIL":
                out.append(f"{address}: the policy grants public access")
        previous = (before or {}).get(attr)
        if previous and previous != document and policy_type in NEW_ACCESS_POLICY_TYPES:
            result = aws(["accessanalyzer", "check-no-new-access", "--region", region,
                          "--policy-type", policy_type, "--new-policy-document", document,
                          "--existing-policy-document", previous])
            if result.get("result") == "FAIL":
                out.append(f"{address}: the policy grants new access")
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("plan_json")
    parser.add_argument("--no-aws", action="store_true", help="skip the Access Analyzer checks")
    parser.add_argument("--region", default="us-east-1")
    parser.add_argument("--allow-unknown", action="append", default=[], metavar="ADDRESS",
                        help="a resource address whose policy may be unknown until the apply "
                             "(printed, not counted; check it right after the apply)")
    args = parser.parse_args(argv)
    with open(args.plan_json, encoding="utf-8") as f:
        plan = json.load(f)
    problems = tag_problems(plan) + region_problems(plan)
    if not args.no_aws:
        problems += policy_problems(plan, args.region, args.allow_unknown)
    for p in problems:
        print(p)
    print(f"{len(problems)} problem(s)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
