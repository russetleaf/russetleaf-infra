# This program is licensed under the terms of the GNU General Public License v3.0.
"""Tests for tools/demo_stack.py, run against a stubbed AWS CLI on an isolated PATH.

The stub is an `aws` executable in a temporary directory, the only directory on
PATH, so a test can never reach the real AWS CLI or an account. It records each
call and answers from the JSON the test writes beside it:
  get-resources-<Region>.json   the Tagging API's answer for that Region
  get-resources-<Region>-<n>.json  its answer to the n-th call only, when present
  key-states.json               {key ARN: KeyState} for kms describe-key
  fail                          when present, every call fails (exit 255)
"""
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import demo_stack as ds  # noqa: E402

STUB = """#!{python}
import json, os, sys
from pathlib import Path
here = Path(os.environ["AWS_STUB_DIR"])
args = sys.argv[1:]
with open(here / "calls.jsonl", "a") as log:
    log.write(json.dumps(args) + "\\n")
if (here / "fail").exists():
    sys.stderr.write("An error occurred (AccessDeniedException)\\n")
    sys.exit(255)
def opt(name):
    return args[args.index(name) + 1]
if args[:2] == ["resourcegroupstaggingapi", "get-resources"]:
    region = opt("--region")
    lines = (here / "calls.jsonl").read_text().splitlines()
    count = sum(1 for line in lines if json.loads(line)[:2] == args[:2] and region in json.loads(line))
    path = here / ("get-resources-" + region + "-" + str(count) + ".json")
    if not path.exists():
        path = here / ("get-resources-" + region + ".json")
    print(path.read_text() if path.exists() else json.dumps({{"ResourceTagMappingList": []}}))
elif args[:2] == ["kms", "describe-key"]:
    states = json.loads((here / "key-states.json").read_text())
    print(json.dumps({{"KeyMetadata": {{"KeyState": states[opt("--key-id")]}}}}))
else:
    sys.stderr.write("stub: unexpected call\\n")
    sys.exit(2)
"""

ACCOUNT = "111122223333"  # AWS's documentation example account, not a real one
BASE_TAGS = {"Project": "russetleaf", "Site": "aws", "Stack": "demo", "ManagedBy": "opentofu"}
VPC_ARN = f"arn:aws:ec2:us-east-1:{ACCOUNT}:vpc/vpc-0abc"
SNAPSHOT_ARN = f"arn:aws:rds:us-east-1:{ACCOUNT}:snapshot:rl-use1-wordpress-final-20261229"
KEY_PENDING = f"arn:aws:kms:us-east-1:{ACCOUNT}:key/1234abcd-0000-0000-0000-000000000001"
KEY_ENABLED = f"arn:aws:kms:us-east-1:{ACCOUNT}:key/1234abcd-0000-0000-0000-000000000002"
ALB_ARN = f"arn:aws:elasticloadbalancing:us-east-1:{ACCOUNT}:loadbalancer/app/k8s-wordpres-abc/0123"
ENI_ARN = f"arn:aws:ec2:us-east-1:{ACCOUNT}:network-interface/eni-0def"


def mapping(arn, **extra):
    tags = {**BASE_TAGS, **extra}
    return {"ResourceARN": arn, "Tags": [{"Key": k, "Value": v} for k, v in tags.items()]}


class StubbedCli(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        stub = self.dir / "aws"
        stub.write_text(STUB.format(python=sys.executable))
        stub.chmod(0o755)
        env = {"PATH": str(self.dir), "AWS_STUB_DIR": str(self.dir)}
        patcher = mock.patch.dict(os.environ, env, clear=True)
        patcher.start()
        self.addCleanup(patcher.stop)
        sleeper = mock.patch.object(ds.time, "sleep")
        self.sleep = sleeper.start()
        self.addCleanup(sleeper.stop)
        self.addCleanup(self.tmp.cleanup)

    def resources(self, region="us-east-1", *mappings):
        (self.dir / f"get-resources-{region}.json").write_text(
            json.dumps({"ResourceTagMappingList": list(mappings)}))

    def key_states(self, states):
        (self.dir / "key-states.json").write_text(json.dumps(states))

    def calls(self):
        path = self.dir / "calls.jsonl"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def run_main(self, argv):
        out, err = io.StringIO(), io.StringIO()
        with mock.patch("sys.stdout", out), mock.patch("sys.stderr", err):
            code = ds.main(argv)
        return code, out.getvalue(), err.getvalue()


class Leftovers(StubbedCli):
    def test_clean_teardown(self):
        self.resources("us-east-1", mapping(SNAPSHOT_ARN), mapping(KEY_PENDING))
        self.key_states({KEY_PENDING: "PendingDeletion"})
        code, out, _ = self.run_main(["leftovers"])
        self.assertEqual(code, 0)
        self.assertIn(f"kept: {SNAPSHOT_ARN} (RDS snapshot)", out)
        self.assertIn(f"kept: {KEY_PENDING} (KMS key pending deletion)", out)
        self.assertIn("0 leftover(s) tagged Stack=demo in us-east-1", out)
        self.assertEqual(self.calls()[0], ["resourcegroupstaggingapi", "get-resources", "--region",
                                           "us-east-1", "--tag-filters", "Key=Stack,Values=demo",
                                           "--output", "json"])

    def test_leftovers_are_reported(self):
        self.resources("us-east-1", mapping(ALB_ARN), mapping(ENI_ARN), mapping(KEY_ENABLED))
        self.key_states({KEY_ENABLED: "Enabled"})
        code, out, _ = self.run_main(["leftovers"])
        self.assertEqual(code, 1)
        for arn in (ALB_ARN, ENI_ARN, KEY_ENABLED):
            self.assertIn(f"leftover: {arn}", out)
        self.assertIn("3 leftover(s)", out)
        # Settled 120 s, then asked three times, 120 s apart
        self.assertEqual([c.args[0] for c in self.sleep.call_args_list], [120, 120, 120])
        self.assertEqual(sum(1 for c in self.calls() if c[1] == "get-resources"), 3)

    def test_a_terminated_resource_that_drops_out_is_not_reported(self):
        # The Tagging API still lists a terminated instance at the first attempt
        instance = f"arn:aws:ec2:us-east-1:{ACCOUNT}:instance/i-0abc"
        (self.dir / "get-resources-us-east-1-1.json").write_text(
            json.dumps({"ResourceTagMappingList": [mapping(instance)]}))
        self.resources("us-east-1", mapping(SNAPSHOT_ARN))
        code, out, err = self.run_main(["leftovers", "--settle-seconds", "30",
                                        "--retry-seconds", "60"])
        self.assertEqual(code, 0)
        self.assertNotIn(instance, out)
        self.assertIn("attempt 1 of 3", err)
        self.assertEqual([c.args[0] for c in self.sleep.call_args_list], [30, 60])

    def test_one_attempt_without_waiting(self):
        self.resources("us-east-1", mapping(ENI_ARN))
        code, _, _ = self.run_main(["leftovers", "--settle-seconds", "0", "--attempts", "1"])
        self.assertEqual(code, 1)
        self.sleep.assert_not_called()

    def test_keep_pattern(self):
        self.resources("us-east-1", mapping(ENI_ARN))
        code, out, _ = self.run_main(["leftovers", "--keep", r":network-interface/"])
        self.assertEqual(code, 0)
        self.assertIn("(--keep :network-interface/)", out)

    def test_every_region_is_searched(self):
        west = "arn:aws:s3:::rl-usw2-test-bucket"
        self.resources("us-west-2", mapping(west))
        code, out, _ = self.run_main(["leftovers", "--attempts", "1",
                                      "--region", "us-east-1", "--region", "us-west-2"])
        self.assertEqual(code, 1)
        self.assertIn(f"leftover: {west}", out)
        self.assertEqual([c[3] for c in self.calls()], ["us-east-1", "us-west-2"])

    def test_json_with_forensic_hold(self):
        snap = f"arn:aws:ec2:us-east-1:{ACCOUNT}:snapshot/snap-0aaa"
        self.resources("us-east-1", mapping(snap, ForensicHold="true"))
        code, out, _ = self.run_main(["leftovers", "--json"])
        self.assertEqual(code, 1)
        self.assertEqual(json.loads(out), {"leftovers": [snap], "kept": [], "forensic_hold": [snap]})

    def test_aws_failure_exits_2(self):
        (self.dir / "fail").write_text("")
        code, out, err = self.run_main(["leftovers"])
        self.assertEqual((code, out), (2, ""))
        self.assertIn("AccessDeniedException", err)

    def test_bad_keep_pattern(self):
        with mock.patch("sys.stderr", io.StringIO()), self.assertRaises(SystemExit) as raised:
            ds.main(["leftovers", "--keep", "("])
        self.assertEqual(raised.exception.code, 2)
        for argv in (["--attempts", "0"], ["--settle-seconds", "-1"], ["--retry-seconds", "-5"]):
            with mock.patch("sys.stderr", io.StringIO()), self.assertRaises(SystemExit) as raised:
                ds.main(["leftovers", *argv])
        self.assertEqual(raised.exception.code, 2)


class Age(StubbedCli):
    NOW = "2026-12-29T20:00:00Z"

    def test_stack_down(self):
        code, out, _ = self.run_main(["age", "--now", self.NOW])
        self.assertEqual(code, 0)
        self.assertIn("Demo stack down", out)

    def test_under_the_limit(self):
        self.resources("us-east-1", mapping(VPC_ARN, DemoStartedAt="2026-12-29T16:30:00Z"),
                       mapping(ALB_ARN))
        code, out, _ = self.run_main(["age", "--now", self.NOW])
        self.assertEqual(code, 0)
        self.assertIn("Demo stack up since 2026-12-29T16:30:00Z: 3.5 hours (limit 6)", out)

    def test_over_the_limit(self):
        self.resources("us-east-1", mapping(VPC_ARN, DemoStartedAt="2026-12-29T13:00:00Z"))
        code, out, _ = self.run_main(["age", "--now", self.NOW, "--limit-hours", "6"])
        self.assertEqual(code, 1)
        self.assertIn("problem: the demo stack has run 7.0 hours, over the limit of 6", out)

    def test_lowered_limit_forces_the_safety_net(self):
        self.resources("us-east-1", mapping(VPC_ARN, DemoStartedAt="2026-12-29T19:30:00Z"))
        code, out, _ = self.run_main(["age", "--now", self.NOW, "--limit-hours", "0.25", "--json"])
        self.assertEqual(code, 1)
        result = json.loads(out)
        self.assertTrue(result["over_limit"])
        self.assertEqual(result["age_hours"], 0.5)

    def test_missing_start_tag_is_a_problem(self):
        self.resources("us-east-1", mapping(VPC_ARN))
        code, out, _ = self.run_main(["age", "--now", self.NOW])
        self.assertEqual(code, 1)
        self.assertIn("no readable DemoStartedAt tag", out)

    def test_start_without_a_zone_is_not_readable(self):
        self.resources("us-east-1", mapping(VPC_ARN, DemoStartedAt="2026-12-29T16:30:00"))
        code, _, _ = self.run_main(["age", "--now", self.NOW])
        self.assertEqual(code, 1)

    def test_forensic_hold_in_json(self):
        self.resources("us-east-1",
                       mapping(VPC_ARN, DemoStartedAt="2026-12-29T10:00:00Z", ForensicHold="true"))
        code, out, _ = self.run_main(["age", "--now", self.NOW, "--json"])
        self.assertEqual(code, 1)
        result = json.loads(out)
        self.assertEqual(result["forensic_hold"], [VPC_ARN])
        self.assertEqual(result["started_at"], "2026-12-29T10:00:00Z")
        self.assertTrue(result["stack_up"])

    def test_invalid_arguments(self):
        with mock.patch("sys.stderr", io.StringIO()):
            for argv in (["age", "--limit-hours", "0"], ["age", "--now", "yesterday"], []):
                with self.assertRaises(SystemExit) as raised:
                    ds.main(argv)
                self.assertEqual(raised.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
