# The GitHub organization's settings as code (Phase 1 step 2.4 spec), imported from
# what step 1.1 and the GitHub organization guide set by hand. Planned and applied by
# CI only: the plan signs in as the GitHub App russetleaf-opentofu-read, the apply as
# russetleaf-opentofu (decision 3). State and saved plans are encrypted (ADR 1054).

terraform {
  required_version = "~> 1.13.0"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }

  # The S3 backend (step 2.1) in russetleaf-shared-services. The state key by its
  # alias, which KMS resolves in the role's own account, so no account ID is written here
  backend "s3" {
    bucket       = "rl-org-opentofu-state-967fm1k3"
    key          = "envs/github/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    kms_key_id   = "alias/rl-org-opentofu-state"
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
