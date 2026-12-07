# Applied from the workstation with the rl-mgmt-admin profile (AWS_PROFILE), never
# with root. allowed_account_ids stops a run signed in to any other account.

provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.management_account_id]

  default_tags {
    tags = {
      Project   = "russetleaf"
      Site      = "shared"
      Env       = "shared"
      ManagedBy = "opentofu"
    }
  }
}
