# What this root reads from the always-on edge (envs/aws-edge, Phase 3 step 1.2): the
# RDS key alias/rl-aws-rds and the demo stack's secrets key alias/rl-aws-secrets,
# both kept with prevent_destroy so they outlive every demo. Read from envs/aws-edge's
# state, which rl-aws-github-demo-apply may read but not write (bootstrap,
# github-roles.tf), and decrypted with the same passphrase (versions.tf,
# remote_state_data_sources). envs/aws-edge is applied before the first demo-up.

data "terraform_remote_state" "edge" {
  backend = "s3"

  config = {
    bucket = "rl-org-opentofu-state-967fm1k3"
    key    = "envs/aws-edge/terraform.tfstate"
    region = "us-east-1"
  }
}

locals {
  # The RDS key: the instance's storage, snapshots and Database Insights (ADR 1043),
  # and Valkey at rest (step 1.6 spec decision 6, decided 2026-12-29: B)
  rds_kms_key_arn = data.terraform_remote_state.edge.outputs.rds_kms_key_arn

  # The secrets key: the master user's secret that RDS manages, the wordpress secret
  # under SECRETS and the Valkey AUTH token's secret (step 1.6 spec decision 7,
  # decided 2026-12-29: B)
  secrets_kms_key_arn = data.terraform_remote_state.edge.outputs.secrets_kms_key_arn
}
