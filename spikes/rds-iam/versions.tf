# The RDS IAM spike (Phase 3 step 1.6 spec, approach 1; decision 2, answered A): does
# a pod log in to RDS Proxy with an IAM token over TLS from PHP, and does the proxy log
# in to RDS for MariaDB with IAM in turn (default_auth_scheme IAM_AUTH)? A throwaway
# root: applied from the workstation, its tests run by hand with the manifests in
# manifests/ (README), then destroyed in the same sitting. Never applied by CI.
#
# State is local (terraform.tfstate here, ignored by Git, and deleted with its backup
# after the destroy, as the README's destroy path shows) and encrypted (ADR 1054)
# with the passphrase of the other roots (Bitwarden item "OpenTofu russetleaf - state
# passphrase"), passed as TF_VAR_state_passphrase. Nothing outlives the sitting, so
# no S3 backend: if the workstation fails mid-spike, the README's leftovers check
# finds the resources by their Spike tag.

terraform {
  # 1.11 or later for the module's ephemeral values and write-only arguments; pinned
  # to the repo's OpenTofu minor version
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  encryption {
    key_provider "pbkdf2" "spike" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "spike" {
      keys = key_provider.pbkdf2.spike
    }

    state {
      method   = method.aes_gcm.spike
      enforced = true
    }

    plan {
      method   = method.aes_gcm.spike
      enforced = true
    }
  }
}
