# The OpenTofu bootstrap (Phase 1 step 2.1): the state bucket, the state passphrase
# in Secrets Manager, and the GitHub OIDC roles. Applied from the workstation only.
# State and saved plans are encrypted (ADR 1054) with a key derived from the state
# passphrase, passed as TF_VAR_state_passphrase. The first apply used local state;
# the state then moved into the bucket it created (tofu init -migrate-state). A lost
# bucket is rebuilt from local state: remove the backend block, apply with import
# blocks, and migrate again (README, "State").

terraform {
  # The spec needs 1.11 or later (write-only arguments); the repo pins 1.13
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

  # The S3 backend (step 2.1): the bucket bootstrap/ created, in russetleaf-shared-services.
  # kms_key_id comes from backend.hcl and the operator's profile from .envrc, both on the
  # workstation only (README, "State"), since the key ARN holds an account ID
  backend "s3" {
    bucket       = "rl-org-opentofu-state-967fm1k3"
    key          = "bootstrap/terraform.tfstate"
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
