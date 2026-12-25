# The on-premises Talos cluster rl-onprem (Phase 1 step 2.2), its Cloudflare tunnel,
# DNS records and Access (step 4.3), and its resources in russetleaf-onprem (step 2.3).
# State and saved plans are encrypted (ADR 1054) with the same passphrase as envs/org
# (Bitwarden item "OpenTofu russetleaf - state passphrase"), passed as
# TF_VAR_state_passphrase. The state holds the cluster's CA keys, so it is never
# written unencrypted. It is in the S3 bucket from step 2.1.

terraform {
  required_version = "~> 1.13.0"

  required_providers {
    talos = {
      source  = "siderolabs/talos"
      version = "0.12.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.6"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.9"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "5.30.0"
    }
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
    key          = "envs/onprem/terraform.tfstate"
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
