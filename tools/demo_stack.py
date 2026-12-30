#!/usr/bin/env python3
# This program is licensed under the terms of the GNU General Public License v3.0.
"""Find what is left of the aws.russetleaf.dev demo stack, and how long it has run.

Phase 3 step 5.1. Every resource of the demo stack carries the tag `Stack=demo`
(the provider's `default_tags` in `envs/aws`), so the Resource Groups Tagging API
(`get-resources`, which the AWS CLI pages through by itself) lists the stack
without knowing its resource types. Two subcommands:

  leftovers   For `demo-down`'s final check after `tofu destroy`, and for the
              stuck-teardown runbook: lists every resource still tagged
              `Stack=demo`. Two kinds are expected to outlive a demo and are
              printed as `kept` without being counted: RDS snapshots (the final
              snapshot, which the next demo restores) and KMS keys in the
              `PendingDeletion` state (the EKS Secrets key, which `demo-down`
              schedules for deletion), checked with `kms describe-key`.
              PENDING THE OPERATOR (step 5.1 decision 4): whether these two kinds
              are left out of the count, as built here, or counted.
              `--keep REGEX` keeps further ARNs. Exit 1 when anything is left.
              The Tagging API goes on listing a deleted resource for a while
              (a terminated instance, for example), so the check first waits
              `--settle-seconds` (default 120), and while anything is left it
              asks again, up to `--attempts` times (default 3) with
              `--retry-seconds` between them (default 120); only what is still
              listed at the last attempt is reported. The runbook, run by hand
              after the stack is long gone, passes `--settle-seconds 0
              --attempts 1`.

  age         For the hourly safety net: finds the stack's VPC (an ARN with
              `:vpc/`) and reads the start time `demo-up` tags it with,
              `DemoStartedAt` (ISO 8601 in UTC, such as 2026-12-29T14:05:00Z).
              Exit 1 when the stack has run longer than `--limit-hours`, or is up
              with no readable start time, since its age is then unknown. No VPC
              means the stack is down: exit 0.

Both report a forensic hold: any resource tagged `ForensicHold=true` (step 5.1c).
While it is set, `demo-down` refuses to run and the safety net alerts without
tearing down, so the workflows read `forensic_hold` from `--json`.

Output: one line per finding, then a summary line; `--json` prints one JSON
object instead. Exit codes: 0 nothing found, 1 a finding (leftovers, or the stack
over its limit or of unknown age), 2 the AWS CLI failed or an argument was
invalid. The calls use the caller's credentials and need
`tag:GetResources` and `kms:DescribeKey` only.

Usage: tools/demo_stack.py leftovers [--region REGION ...] [--keep REGEX ...]
                                     [--settle-seconds N] [--attempts N]
                                     [--retry-seconds N] [--json]
       tools/demo_stack.py age [--region REGION ...] [--limit-hours N] [--now TIME] [--json]
"""
import argparse
import datetime
import json
import re
import subprocess
import sys
import time

STACK_TAG = ("Stack", "demo")
START_TAG = "DemoStartedAt"
HOLD_TAG = ("ForensicHold", "true")
DEFAULT_REGIONS = ["us-east-1"]
DEFAULT_LIMIT_HOURS = 6.0
# ARNs expected to outlive a demo without a further check
KEPT_PATTERNS = [
    (re.compile(r"^arn:aws:rds:[^:]+:[^:]+:(snapshot|cluster-snapshot):"), "RDS snapshot"),
]
KMS_KEY = re.compile(r"^arn:aws:kms:[^:]+:[^:]+:key/")
VPC = re.compile(r"^arn:aws:ec2:[^:]+:[^:]+:vpc/")
ERR_FOUND = 1
ERR_AWS = 2


class AwsError(Exception):
    """The AWS CLI failed."""


def aws(args):
    """Run the AWS CLI and return its JSON output."""
    try:
        proc = subprocess.run(["aws", *args, "--output", "json"], capture_output=True,
                              text=True, check=False)
    except FileNotFoundError as exc:
        raise AwsError("the AWS CLI (aws) is not installed") from exc
    if proc.returncode != 0:
        raise AwsError(f"aws {' '.join(args[:2])} failed: {proc.stderr.strip()}")
    return json.loads(proc.stdout or "{}")


def tags_of(mapping):
    return {t["Key"]: t["Value"] for t in mapping.get("Tags", [])}


def stack_resources(regions):
    """Return [(arn, tags)] for every resource tagged Stack=demo in the Regions."""
    key, value = STACK_TAG
    found = []
    for region in regions:
        page = aws(["resourcegroupstaggingapi", "get-resources", "--region", region,
                    "--tag-filters", f"Key={key},Values={value}"])
        for mapping in page.get("ResourceTagMappingList", []):
            found.append((mapping["ResourceARN"], tags_of(mapping)))
    return found


def held(resources):
    key, value = HOLD_TAG
    return [arn for arn, tags in resources if tags.get(key) == value]


def key_state(arn):
    region = arn.split(":")[3]
    return aws(["kms", "describe-key", "--region", region, "--key-id", arn])["KeyMetadata"]["KeyState"]


def classify(resources, keep):
    """Split resources into leftovers and kept ones, with the reason each is kept."""
    leftovers, kept = [], []
    patterns = KEPT_PATTERNS + [(re.compile(p), f"--keep {p}") for p in keep]
    for arn, _ in resources:
        reason = next((why for pattern, why in patterns if pattern.search(arn)), None)
        if reason is None and KMS_KEY.search(arn) and key_state(arn) == "PendingDeletion":
            reason = "KMS key pending deletion"
        if reason:
            kept.append((arn, reason))
        else:
            leftovers.append(arn)
    return leftovers, kept


def parse_time(value):
    """Parse an ISO 8601 time with a zone, or return None."""
    try:
        when = datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except (AttributeError, ValueError):
        return None
    return when if when.tzinfo else None


def leftovers_command(args):
    if args.settle_seconds:
        time.sleep(args.settle_seconds)
    for attempt in range(1, args.attempts + 1):
        resources = stack_resources(args.region)
        leftovers, kept = classify(resources, args.keep)
        if not leftovers or attempt == args.attempts:
            break
        print(f"{len(leftovers)} leftover(s) listed; asking again in {args.retry_seconds} s "
              f"(attempt {attempt} of {args.attempts})", file=sys.stderr)
        time.sleep(args.retry_seconds)
    holds = held(resources)
    result = {"leftovers": leftovers, "kept": [{"arn": a, "reason": r} for a, r in kept],
              "forensic_hold": holds}
    if args.json:
        print(json.dumps(result, indent=2))
    else:
        for arn in leftovers:
            print(f"leftover: {arn}")
        for arn, reason in kept:
            print(f"kept: {arn} ({reason})")
        for arn in holds:
            print(f"forensic hold: {arn}")
        print(f"{len(leftovers)} leftover(s) tagged Stack=demo in {', '.join(args.region)}")
    return ERR_FOUND if leftovers else 0


def age_command(args):
    resources = stack_resources(args.region)
    vpcs = [(arn, tags) for arn, tags in resources if VPC.search(arn)]
    result = {"stack_up": bool(vpcs), "vpcs": [arn for arn, _ in vpcs], "started_at": None,
              "age_hours": None, "limit_hours": args.limit_hours, "over_limit": False,
              "forensic_hold": held(resources), "problems": []}
    starts = []
    for arn, tags in vpcs:
        when = parse_time(tags.get(START_TAG, ""))
        if when is None:
            result["problems"].append(f"{arn}: no readable {START_TAG} tag, so the stack's age is unknown")
        else:
            starts.append(when)
    if starts:
        start = min(starts)
        age = (args.now - start).total_seconds() / 3600
        result["started_at"] = start.astimezone(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        result["age_hours"] = round(age, 2)
        if age > args.limit_hours:
            result["over_limit"] = True
            result["problems"].append(
                f"the demo stack has run {age:.1f} hours, over the limit of {args.limit_hours:g}")
    if args.json:
        print(json.dumps(result, indent=2))
    else:
        if not vpcs:
            print(f"Demo stack down: no VPC tagged Stack=demo in {', '.join(args.region)}")
        elif result["started_at"]:
            print(f"Demo stack up since {result['started_at']}: {result['age_hours']:.1f} hours "
                  f"(limit {args.limit_hours:g})")
        for problem in result["problems"]:
            print(f"problem: {problem}")
        for arn in result["forensic_hold"]:
            print(f"forensic hold: {arn} (alert only; demo-down refuses to run)")
    return ERR_FOUND if result["problems"] else 0


def parse_args(argv):
    parser = argparse.ArgumentParser(description="Find the demo stack's leftovers and age.")
    sub = parser.add_subparsers(dest="command", required=True)
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--region", action="append",
                        help="a Region to search (repeatable; default: us-east-1)")
    common.add_argument("--json", action="store_true", help="print one JSON object")
    left = sub.add_parser("leftovers", parents=[common],
                          help="list resources still tagged Stack=demo")
    left.add_argument("--keep", action="append", default=[], metavar="REGEX",
                      help="an ARN pattern expected to outlive a demo (repeatable)")
    left.add_argument("--settle-seconds", type=int, default=120,
                      help="wait before the first check (default: 120)")
    left.add_argument("--attempts", type=int, default=3,
                      help="checks while anything is left (default: 3)")
    left.add_argument("--retry-seconds", type=int, default=120,
                      help="wait between checks (default: 120)")
    age = sub.add_parser("age", parents=[common], help="the stack's age from its VPC's start tag")
    age.add_argument("--limit-hours", type=float, default=DEFAULT_LIMIT_HOURS,
                     help="the longest the stack may run (default: 6)")
    age.add_argument("--now", help="the time to measure from, ISO 8601 with a zone (default: now)")
    args = parser.parse_args(argv)
    args.region = args.region or list(DEFAULT_REGIONS)
    if args.command == "leftovers":
        for pattern in args.keep:
            try:
                re.compile(pattern)
            except re.error as exc:
                parser.error(f"--keep {pattern}: {exc}")
        if args.settle_seconds < 0 or args.retry_seconds < 0 or args.attempts < 1:
            parser.error("--settle-seconds and --retry-seconds must be 0 or more, "
                         "and --attempts at least 1")
    else:
        if args.limit_hours <= 0:
            parser.error("--limit-hours must be above 0")
        if args.now is None:
            args.now = datetime.datetime.now(datetime.timezone.utc)
        else:
            args.now = parse_time(args.now) or parser.error("--now must be ISO 8601 with a zone")
    return args


def main(argv=None):
    args = parse_args(argv)
    command = leftovers_command if args.command == "leftovers" else age_command
    try:
        return command(args)
    except AwsError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return ERR_AWS


if __name__ == "__main__":
    sys.exit(main())
