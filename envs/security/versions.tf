# The organization's security services (Phase 1 step 2.1b): the Log Archive buckets,
# the organization trail, GuardDuty, Security Hub CSPM, AWS Config, IAM Access Analyzer
# and the alerts, run from Security Tooling as the delegated administrator, with a
# provider for each account (providers.tf).
# State and saved plans are encrypted (ADR 1054) with the state passphrase, which each
# folder's .envrc reads from Secrets Manager (bootstrap/ README, "State").

terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }

  # The S3 backend (step 2.1): kms_key_id from backend.hcl and the operator's profile
  # from .envrc, both on the workstation only (bootstrap/ README, "State")
  backend "s3" {
    bucket       = "rl-org-opentofu-state-967fm1k3"
    key          = "envs/security/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }

  encryption {
    key_provider "pbkdf2" "v1" {
      passphrase = var.state_passphrase_previous
    }

    key_provider "pbkdf2" "v2" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "v1" {
      keys = key_provider.pbkdf2.v1
    }

    method "aes_gcm" "v2" {
      keys = key_provider.pbkdf2.v2
    }

    state {
      method   = method.aes_gcm.v2
      enforced = true
      fallback {
        method = method.aes_gcm.v1
      }
    }

    plan {
      method   = method.aes_gcm.v2
      enforced = true
      fallback {
        method = method.aes_gcm.v1
      }
    }
  }
}
