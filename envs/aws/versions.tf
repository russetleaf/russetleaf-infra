# The aws.russetleaf.dev demo stack (Phase 3 plan steps 1.3 to 1.7; ADR 3006), in
# russetleaf-aws, created by demo-up and destroyed by demo-down after every demo. Step
# 1.3 adds the network, step 1.4 the EKS cluster, step 1.5 Karpenter and step 1.8 Argo
# CD; the databases and the application's resources join it in steps 1.6 and 1.7.
# State and saved plans are encrypted (ADR 1054) with the same passphrase as envs/org
# (Bitwarden item "OpenTofu russetleaf - state passphrase"), passed as
# TF_VAR_state_passphrase. It is in the S3 bucket from Phase 1 step 2.1.

terraform {
  required_version = "~> 1.13.0"

  # The providers' exact versions are pinned by .terraform.lock.hcl, which tofu init
  # follows; Renovate proposes each update as a pull request. The constraints are the
  # ones the modules ask for (modules/eks-cluster, eks-argocd) and envs/onprem uses
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    # Cilium, Karpenter and Argo CD, installed in the same apply as the cluster
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
    }
    # Argo CD's namespace and its notifications Secret (modules/eks-argocd)
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.6"
    }
    # Argo CD's values files from russetleaf-gitops at a pinned commit (argocd.tf)
    http = {
      source  = "hashicorp/http"
      version = "~> 3.6"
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
  }
}
