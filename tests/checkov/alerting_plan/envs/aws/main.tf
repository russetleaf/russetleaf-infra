# Fixture, never applied: a root outside envs/dr that calls modules/alerting, so a
# saved plan's scan with --repo-root-for-plan-enrichment finds the module's
# checkov:skip=CKV_RL_3 on the Amazon Q Developer configurations in us-west-2
# (tools/tests/test_checkov_policies.py). The IDs and ARNs are made up.

provider "aws" {
  region = "us-east-1"
}

module "alerting" {
  source = "../../../../../modules/alerting"

  scope         = "aws"
  kms_key_arn   = "arn:aws:kms:us-east-1:111111111111:key/00000000-0000-0000-0000-000000000000"
  slack_team_id = "T0000000000"
  slack_channel_ids = {
    alerts   = "C0000000001"
    critical = "C0000000002"
    costs    = "C0000000003"
  }
}
