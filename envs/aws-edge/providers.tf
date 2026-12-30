# russetleaf-aws, in us-east-1, where CloudFront's certificate, its web ACL and the
# DNSSEC key must be; allowed_account_ids stops a run signed in to any other account.
# Credentials come from the environment: in CI, the OIDC roles of step 1.1
# (rl-aws-github-edge-plan on pull requests, rl-aws-github-edge-apply in the apply
# environment); on the workstation, AWS_PROFILE=rl-aws-admin (README). The tags are
# option A of the step 0.2 spec's tagging brief: the Phase 1 set plus Stack=edge, which
# envs/org activates as a cost allocation tag once this stack carries it.
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project   = "russetleaf"
      Site      = "aws"
      Env       = "prod"
      Stack     = "edge"
      ManagedBy = "opentofu"
    }
  }
}

# The NS and DS records in the russetleaf.dev zone (ADR 3010). The provider reads its
# API token from CLOUDFLARE_API_TOKEN, never from a file or a variable; the token needs
# DNS edit on the russetleaf.dev zone only (spec 1.2, Depends on). Which token CI uses
# is PENDING the operator: step 1.2 decision 8, whose recommendation, A, is a new
# account token rl-aws-opentofu with DNS edit on russetleaf.dev only.
provider "cloudflare" {}

provider "random" {}
