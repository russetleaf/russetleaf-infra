# One provider per account, each with the operator's admin profile for it, in
# us-east-1; resources in us-west-2 set `region` (provider v6). allowed_account_ids
# stops a run signed in to any other account. Applied from the workstation until step
# 2.4's pipeline.

locals {
  default_tags = {
    Project   = "russetleaf"
    Site      = "shared"
    Env       = "shared"
    ManagedBy = "opentofu"
  }

  # The Regions the SCPs allow, where every service here runs
  regions = toset(["us-east-1", "us-west-2"])
}

# russetleaf-management
provider "aws" {
  alias               = "mgmt"
  region              = "us-east-1"
  profile             = "rl-mgmt-admin"
  allowed_account_ids = [var.account_ids["mgmt"]]

  default_tags {
    tags = local.default_tags
  }
}

# russetleaf-security-tooling
provider "aws" {
  alias               = "security"
  region              = "us-east-1"
  profile             = "rl-security-admin"
  allowed_account_ids = [var.account_ids["security"]]

  default_tags {
    tags = local.default_tags
  }
}

# russetleaf-log-archive
provider "aws" {
  alias               = "logs"
  region              = "us-east-1"
  profile             = "rl-logs-admin"
  allowed_account_ids = [var.account_ids["logs"]]

  default_tags {
    tags = local.default_tags
  }
}

# russetleaf-shared-services
provider "aws" {
  alias               = "shared"
  region              = "us-east-1"
  profile             = "rl-shared-admin"
  allowed_account_ids = [var.account_ids["shared"]]

  default_tags {
    tags = local.default_tags
  }
}

# russetleaf-onprem
provider "aws" {
  alias               = "onprem"
  region              = "us-east-1"
  profile             = "rl-onprem-admin"
  allowed_account_ids = [var.account_ids["onprem"]]

  default_tags {
    tags = local.default_tags
  }
}

# russetleaf-backup
provider "aws" {
  alias               = "backup"
  region              = "us-east-1"
  profile             = "rl-backup-admin"
  allowed_account_ids = [var.account_ids["backup"]]

  default_tags {
    tags = local.default_tags
  }
}

# russetleaf-policy-test
provider "aws" {
  alias               = "policytest"
  region              = "us-east-1"
  profile             = "rl-policytest-admin"
  allowed_account_ids = [var.account_ids["policytest"]]

  default_tags {
    tags = local.default_tags
  }
}
