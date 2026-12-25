# The AWS Organization, from the management account (Phase 1 step 2.0).
# State and saved plans are encrypted (ADR 1054): a key derived from the state
# passphrase (Bitwarden item "OpenTofu russetleaf - state passphrase"), passed as
# TF_VAR_state_passphrase. The state is in the S3 bucket from step 2.1.

terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  # The S3 backend (step 2.1): the bucket bootstrap/ created, in russetleaf-shared-services.
  # kms_key_id comes from backend.hcl and the operator's profile from .envrc, both on the
  # workstation only (README, "State"), since the key ARN holds an account ID
  backend "s3" {
    bucket       = "rl-org-opentofu-state-967fm1k3"
    key          = "envs/org/terraform.tfstate"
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
