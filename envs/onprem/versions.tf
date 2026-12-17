# The on-premises Talos cluster rl-onprem (Phase 1 step 2.2), and its Cloudflare
# tunnel, DNS records and Access (step 4.3).
# State and saved plans are encrypted (ADR 1054) with the same passphrase as envs/org
# (Bitwarden item "OpenTofu russetleaf - state passphrase"), passed as
# TF_VAR_state_passphrase. The state holds the cluster's CA keys, so it is never
# written unencrypted. It is local until step 2.1 moves it to S3.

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
