# russetleaf-aws, in us-east-1; allowed_account_ids stops a run signed in to any other
# account. Credentials come from the environment: in CI, the OIDC roles of step 1.1
# (rl-aws-github-demo-apply in demo-up and demo-down); on the workstation,
# AWS_PROFILE=rl-aws-admin (README). The tags are option A of the step 0.2 spec's
# tagging brief: the Phase 1 set plus Stack=demo, which the demo apply role's Stack
# guard requires on everything it creates (bootstrap/stack-guard.tf) and by which
# demo-down's leftovers check finds what a destroy missed.
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project   = "russetleaf"
      Site      = "aws"
      Env       = "prod"
      Stack     = "demo"
      ManagedBy = "opentofu"
    }
  }
}
