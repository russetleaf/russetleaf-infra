# russetleaf-aws, in us-east-1; allowed_account_ids stops a run signed in to any other
# account. Credentials come from the environment: in CI, the OIDC roles of step 1.1
# (rl-aws-github-demo-apply in demo-up and demo-down); on the workstation,
# AWS_PROFILE=rl-aws-admin (README). The tags are option A of the step 0.2 spec's
# tagging brief: the Phase 1 set plus Stack=demo, which the demo apply role's Stack
# guard requires on everything it creates (bootstrap/stack-guard.tf) and by which
# demo-down's leftovers check finds what a destroy missed.
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      Project   = "russetleaf"
      Site      = "aws"
      Env       = "prod"
      Stack     = "demo"
      ManagedBy = "opentofu"
    }
  }
}

# The cluster's API, for the Helm releases (Cilium, Karpenter, Argo CD) and Argo CD's
# namespace and Secret, all created in the same apply as the cluster. The token comes
# from `aws eks get-token` at each call, with the same AWS credentials as the AWS
# provider (the environment's), so no kubeconfig and no long-lived token is written;
# the access entry that admits the apply role is modules/eks-cluster's (step 1.4 spec,
# "Access entries").
locals {
  eks_exec = {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", module.eks.cluster_name, "--region", "us-east-1", "--output", "json"]
  }
}

provider "helm" {
  kubernetes = {
    host                   = module.eks.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)
    exec                   = local.eks_exec
  }
}

provider "kubernetes" {
  host                   = module.eks.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks.cluster_certificate_authority_data)

  exec {
    api_version = local.eks_exec.api_version
    command     = local.eks_exec.command
    args        = local.eks_exec.args
  }
}
