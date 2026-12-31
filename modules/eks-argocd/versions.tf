terraform {
  required_version = "~> 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
    # The root module configures the Helm and Kubernetes providers with the cluster's
    # endpoint and an exec credential (modules/eks-cluster's outputs)
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
    }
    # kubernetes_secret_v1's write-only data_wo, added in 2.36.0; 3.2.1 fixed its
    # "Missing Resource Identity After Create" error
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.6"
    }
  }
}
