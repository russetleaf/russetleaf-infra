# The aws.russetleaf.dev demo stack (Phase 3 plan steps 1.3 to 1.7; ADR 3006), in
# russetleaf-aws, created by demo-up and destroyed by demo-down after every demo. Step
# 1.3 adds the network and step 1.6 the database and the cache; the EKS cluster,
# Karpenter and the application's resources join it in the other steps.
# State and saved plans are encrypted (ADR 1054) with the same passphrase as envs/org
# (Bitwarden item "OpenTofu russetleaf - state passphrase"), passed as
# TF_VAR_state_passphrase. It is in the S3 bucket from Phase 1 step 2.1.

terraform {
  required_version = "~> 1.13.0"

  # The provider's exact version is pinned by .terraform.lock.hcl, which tofu init
  # follows; Renovate proposes each update as a pull request
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    # The Valkey AUTH token's ephemeral value (modules/elasticache-valkey); 3.7
    # introduced the ephemeral random_password
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }

  # The S3 backend (Phase 1 step 2.1): the bucket bootstrap/ created, in
  # russetleaf-shared-services, under this root's own key, which step 1.1's
  # rl-aws-github-demo-plan and rl-aws-github-demo-apply roles may reach. kms_key_id
  # comes from backend.hcl and the operator's profile from .envrc, both on the
  # workstation only (bootstrap README, "State"), since the key ARN holds an account ID
  backend "s3" {
    bucket       = "rl-org-opentofu-state-967fm1k3"
    key          = "envs/aws/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }

  encryption {
    # v2 since the passphrase rotation of 2026-12-25 (the OpenTofu state runbook,
    # Part 4); key providers and methods are never renamed, so the next is v3
    key_provider "pbkdf2" "v2" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "v2" {
      keys = key_provider.pbkdf2.v2
    }

    state {
      method   = method.aes_gcm.v2
      enforced = true
    }

    plan {
      method   = method.aes_gcm.v2
      enforced = true
    }

    # envs/aws-edge's state (edge.tf), encrypted with the same passphrase
    remote_state_data_sources {
      default {
        method = method.aes_gcm.v2
      }
    }
  }
}
