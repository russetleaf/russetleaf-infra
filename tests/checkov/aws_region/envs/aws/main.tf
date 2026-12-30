# Fixture for CKV_RL_2 and CKV_RL_3 (.checkov/aws_region.py), never applied: a root
# outside envs/dr. Blocks named pass_* must pass, fail_* must fail, and unknown_* get
# no result (tools/tests/test_checkov_policies.py).

variable "region" {
  description = "A Region Checkov cannot resolve in the source: no default."
  type        = string
}

provider "aws" {
  region = "us-east-1"
}

provider "aws" {
  alias  = "fail_variable"
  region = var.region
}

resource "aws_sns_topic" "unknown_variable_argument" {
  region = var.region
  name   = "rl-fixture-unknown-variable-argument"
}

provider "aws" {
  alias  = "fail_west"
  region = "us-west-2"
}

provider "aws" {
  alias = "fail_unset"
}

resource "aws_sns_topic" "pass_provider_region" {
  name = "rl-fixture-pass-provider-region"
}

resource "aws_sns_topic" "pass_east_argument" {
  region = "us-east-1"
  name   = "rl-fixture-pass-east-argument"
}

resource "aws_sns_topic" "fail_west_argument" {
  region = "us-west-2"
  name   = "rl-fixture-fail-west-argument"
}

resource "aws_sns_topic" "fail_other_argument" {
  region = "eu-west-1"
  name   = "rl-fixture-fail-other-argument"
}
