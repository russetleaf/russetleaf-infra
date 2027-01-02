# russetleaf-aws, with the operator's admin profile, in us-east-1; allowed_account_ids
# stops a run signed in to any other account. The tags meet the Organization's tag
# policy (Project, Site and Env values are enforced on EC2 resources); Spike marks
# everything this root creates, for the guide's leftovers check.

locals {
  tags = {
    Project   = "russetleaf"
    Site      = "aws"
    Env       = "staging"
    ManagedBy = "opentofu"
    Spike     = "bottlerocket"
  }
}

provider "aws" {
  region              = "us-east-1"
  profile             = var.aws_profile
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = local.tags
  }
}

# Cilium is installed by the Helm provider right after the node group exists, as the
# step 1.4 spec builds it; the token comes from the AWS CLI with the same profile.
provider "helm" {
  kubernetes = {
    host                   = aws_eks_cluster.this.endpoint
    cluster_ca_certificate = base64decode(aws_eks_cluster.this.certificate_authority[0].data)
    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args = [
        "eks", "get-token",
        "--cluster-name", aws_eks_cluster.this.name,
        "--region", "us-east-1",
        "--profile", var.aws_profile,
      ]
    }
  }
}
