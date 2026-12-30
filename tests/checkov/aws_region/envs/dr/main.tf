# Fixture for CKV_RL_2 and CKV_RL_3 (.checkov/aws_region.py), never applied: the
# envs/dr root, where us-west-2 is allowed too. Blocks named pass_* must pass and
# fail_* must fail (tools/tests/test_checkov_policies.py).

provider "aws" {
  region = "us-west-2"
}

provider "aws" {
  alias  = "pass_east"
  region = "us-east-1"
}

provider "aws" {
  alias  = "fail_other"
  region = "eu-west-1"
}

resource "aws_sns_topic" "pass_west_argument" {
  region = "us-west-2"
  name   = "rl-fixture-pass-west-argument"
}

resource "aws_sns_topic" "pass_east_argument" {
  region = "us-east-1"
  name   = "rl-fixture-pass-east-argument"
}

resource "aws_sns_topic" "fail_other_argument" {
  region = "eu-central-1"
  name   = "rl-fixture-fail-other-argument"
}
