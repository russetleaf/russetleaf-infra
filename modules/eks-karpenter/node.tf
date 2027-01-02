# The node role and instance profile rl-<site>-karpenter-node for the nodes Karpenter
# launches (step 1.5 spec, "Node role"), with an access entry of type EC2_LINUX so
# those nodes can join the cluster.
#
# The managed policies are those Karpenter's reference names for nodes, except:
# - AmazonEKS_CNI_Policy is left off, since the VPC CNI's aws-node has its own Pod
#   Identity role (modules/eks-cluster; step 0.2 decision 2, A);
# - AmazonSSMManagedInstanceCore is var.node_role_ssm_managed_instance_core, false by
#   default: step 1.5 decision 3, answered A (2026-12-31): the policy stays off the
#   node role and is attached only during an incident, by step 5.1c's runbook.
#
# The nodes' operating system is Bottlerocket (step 0.2 decision 5, answered B,
# pending the step 1.4 spike, AL2023 the fallback): var.node_ami_family, output for
# step 2.3's EC2NodeClass in russetleaf-gitops, which sets amiFamily and its
# amiSelectorTerms alias from it and names this instance profile in
# spec.instanceProfile.

locals {
  node_name = "${local.site_prefix}-karpenter-node"

  node_policies = merge(
    {
      worker   = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
      ecr_pull = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly"
    },
    var.node_role_ssm_managed_instance_core ? { ssm = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore" } : {},
  )
}

data "aws_iam_policy_document" "node_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  name               = local.node_name
  description        = "Nodes Karpenter launches for ${var.cluster_name} (Phase 3 step 1.5)"
  assume_role_policy = data.aws_iam_policy_document.node_trust.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = local.node_policies

  role       = aws_iam_role.node.name
  policy_arn = each.value
}

resource "aws_iam_instance_profile" "node" {
  name = local.node_name
  role = aws_iam_role.node.name
  tags = var.tags
}

resource "aws_eks_access_entry" "node" {
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.node.arn
  type          = "EC2_LINUX"
  tags          = var.tags
}
