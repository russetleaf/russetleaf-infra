# The always-on edge of aws.russetleaf.dev (Phase 3 step 1.2), in russetleaf-aws:
# the delegated, DNSSEC-signed zone, the CloudFront distribution on the flat-rate Free
# plan with its edge web ACL, and the buckets and keys that outlive every demo.
# State and saved plans are encrypted (ADR 1054) with the same passphrase as envs/org
# (Bitwarden item "OpenTofu russetleaf - state passphrase"), passed as
# TF_VAR_state_passphrase. The state holds the origin secret, so it is never written
# unencrypted. It is in the S3 bucket from Phase 1 step 2.1.

terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "5.30.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }

  # The S3 backend (Phase 1 step 2.1): the bucket bootstrap/ created, in
  # russetleaf-shared-services, under this root's own key, which step 1.1's
  # rl-aws-github-edge-plan and rl-aws-github-edge-apply roles may reach. kms_key_id
  # comes from backend.hcl and the operator's profile from .envrc, both on the
  # workstation only (bootstrap README, "State"), since the key ARN holds an account ID
  backend "s3" {
    bucket       = "rl-org-opentofu-state-967fm1k3"
    key          = "envs/aws-edge/terraform.tfstate"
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
  }
}
