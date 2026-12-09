# The AWS Organization, from the management account (Phase 1 step 2.0).
# State and saved plans are encrypted (ADR 1054): a key derived from the state
# passphrase (Bitwarden item "OpenTofu russetleaf - state passphrase"), passed as
# TF_VAR_state_passphrase. The state is local until step 2.1 moves it to S3.

terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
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
