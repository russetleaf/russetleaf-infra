# russetleaf-aws, with the operator's admin profile, in us-east-1; allowed_account_ids
# stops a run signed in to any other account. The tags meet the Organization's tag
# policy, as the Bottlerocket spike's do; Spike marks everything this root creates,
# for the README's leftovers check.

provider "aws" {
  region              = "us-east-1"
  profile             = var.aws_profile
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project   = "russetleaf"
      Site      = "aws"
      Env       = "staging"
      ManagedBy = "opentofu"
      Spike     = "rds-iam"
    }
  }
}
