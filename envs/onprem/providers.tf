# The Talos provider talks to each node's apid (port 50000) over WireGuard; it has no
# provider-level settings. The Helm provider only renders charts (helm_template) for
# Talos's inline manifests and never connects to a cluster.

provider "talos" {}

provider "helm" {}

# The Cloudflare provider reads the account API token rl-onprem-opentofu from
# CLOUDFLARE_API_TOKEN (README, Part 1), never from a file or a variable.
provider "cloudflare" {}

# russetleaf-onprem (step 2.3), with the operator's admin profile, in us-east-1 (SES's
# Region too); allowed_account_ids stops a run signed in to any other account. Applied
# from the workstation until step 2.4's pipeline.
provider "aws" {
  region              = "us-east-1"
  profile             = "rl-onprem-admin"
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project   = "russetleaf"
      Site      = "onprem"
      Env       = "prod"
      ManagedBy = "opentofu"
    }
  }
}

# The same account, for the staging resources (step 5.6): only the Env tag differs
provider "aws" {
  alias               = "staging"
  region              = "us-east-1"
  profile             = "rl-onprem-admin"
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project   = "russetleaf"
      Site      = "onprem"
      Env       = "staging"
      ManagedBy = "opentofu"
    }
  }
}
