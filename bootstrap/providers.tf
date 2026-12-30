# One provider per member account, each with the operator's admin profile for that
# account; allowed_account_ids stops a run signed in to any other account. No
# provider for the management account: no CI role is created there (step 2.1 spec,
# decision 2), and envs/org stays applied from the workstation.

locals {
  default_tags = {
    Project   = "russetleaf"
    Site      = "shared"
    Env       = "shared"
    ManagedBy = "opentofu"
  }
}

provider "aws" {
  alias               = "shared"
  region              = "us-east-1"
  profile             = "rl-shared-admin"
  allowed_account_ids = [var.account_ids["shared"]]

  default_tags {
    tags = local.default_tags
  }
}

provider "aws" {
  alias               = "onprem"
  region              = "us-east-1"
  profile             = "rl-onprem-admin"
  allowed_account_ids = [var.account_ids["onprem"]]

  default_tags {
    tags = local.default_tags
  }
}

provider "aws" {
  alias               = "security"
  region              = "us-east-1"
  profile             = "rl-security-admin"
  allowed_account_ids = [var.account_ids["security"]]

  default_tags {
    tags = local.default_tags
  }
}

provider "aws" {
  alias               = "logs"
  region              = "us-east-1"
  profile             = "rl-logs-admin"
  allowed_account_ids = [var.account_ids["logs"]]

  default_tags {
    tags = local.default_tags
  }
}

provider "aws" {
  alias               = "backup"
  region              = "us-east-1"
  profile             = "rl-backup-admin"
  allowed_account_ids = [var.account_ids["backup"]]

  default_tags {
    tags = local.default_tags
  }
}

provider "aws" {
  alias               = "policytest"
  region              = "us-east-1"
  profile             = "rl-policytest-admin"
  allowed_account_ids = [var.account_ids["policytest"]]

  default_tags {
    tags = local.default_tags
  }
}

provider "aws" {
  alias               = "aws"
  region              = "us-east-1"
  profile             = "rl-aws-admin"
  allowed_account_ids = [var.account_ids["aws"]]

  default_tags {
    tags = local.default_tags
  }
}
