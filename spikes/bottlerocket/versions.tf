# The Bottlerocket spike (Phase 3 step 1.4 spec, first task; decision 5 of the step
# 0.2 spec, answered B: Bottlerocket if this spike passes, otherwise Amazon Linux
# 2023). A throwaway root: applied from the workstation, its four pass criteria and
# the AVML check run by hand (the setup guide "Bottlerocket spike" in
# russetleaf-docs), then destroyed in the same sitting. Never applied by CI.
#
# State is local (terraform.tfstate here, ignored by Git, and deleted with its backup
# after the destroy, as the README's destroy path shows) and encrypted (ADR 1054)
# with the passphrase of the other roots (Bitwarden item "OpenTofu russetleaf - state
# passphrase"), passed as TF_VAR_state_passphrase. Nothing outlives the sitting, so
# no S3 backend: if the workstation fails mid-spike, the guide's leftovers check finds
# the resources by their Spike tag.

terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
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
