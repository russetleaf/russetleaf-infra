terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    # Cilium is installed by OpenTofu's Helm provider right after the node group
    # exists (Phase 3 plan step 1.4); the root module configures the provider with
    # the cluster's endpoint and an exec credential
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
    }
  }
}
