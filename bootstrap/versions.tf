# The OpenTofu bootstrap (Phase 1 step 2.1): the state bucket, the state passphrase
# in Secrets Manager, and the GitHub OIDC roles. Applied from the workstation only.
# State and saved plans are encrypted (ADR 1054) with a key derived from the state
# passphrase, passed as TF_VAR_state_passphrase. The first apply uses local state;
# the state then moves into the bucket it created (tofu init -migrate-state), and a
# lost bucket is rebuilt the same way, from local state.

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

  encryption {
    key_provider "pbkdf2" "v1" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "v1" {
      keys = key_provider.pbkdf2.v1
    }

    state {
      method   = method.aes_gcm.v1
      enforced = true
    }

    plan {
      method   = method.aes_gcm.v1
      enforced = true
    }
  }
}
