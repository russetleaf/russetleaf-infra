# The managed node group rl-use1-sys on Bottlerocket (the aws-k8s-<version> variant,
# pinned by release), as modules/eks-cluster builds it: IMDSv2 required with a hop
# limit of 1, encrypted gp3 volumes in Bottlerocket's two-volume layout, nodes named
# by instance ID, and ADR 1034's kubelet settings as Bottlerocket TOML settings
# (settings.kubernetes.seccomp-default, pod-pids-limit, eviction-hard), which EKS
# merges with its own since the launch template names no AMI. Pass criterion 1 reads
# them back from the kubelet's configz.
#
# For the AVML check only (not a pass criterion), the node role carries
# AmazonSSMManagedInstanceCore and the control container (the SSM agent) is on, so the
# guide can enable the admin container through apiclient and run AVML there.
# pending: whether step 1.5 decision 3's answer (A) also covers the managed node group
# is an open question to the operator. Step 1.5 decision 3, answered A 2026-12-29
# (record pending the operator's PR, docs branch agent/p3-1.5-d3-ssm-decided), keeps
# the SSM policy off Karpenter's node role and states this spike-only exception. The
# role is destroyed with the spike.

locals {
  node_group_name = "${local.name}-sys"

  bottlerocket_user_data = join("\n", concat(
    [
      "[settings.kubernetes]",
      "seccomp-default = true",
      "pod-pids-limit = ${var.pod_pids_limit}",
      "",
      "[settings.kubernetes.eviction-hard]",
    ],
    [for k in sort(keys(var.eviction_hard)) : "\"${k}\" = \"${var.eviction_hard[k]}\""],
    [
      "",
      "[settings.host-containers.control]",
      "enabled = true",
      "",
      "[settings.host-containers.admin]",
      "enabled = false",
      "",
    ],
  ))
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
  name               = "rl-aws-eks-node-test"
  description        = "The Bottlerocket spike's nodes (Phase 3 step 1.4); destroyed with the spike"
  assume_role_policy = data.aws_iam_policy_document.node_trust.json
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = {
    worker   = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
    ecr_pull = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly"
    # pending: whether step 1.5 decision 3's answer (A) also covers the managed node
    # group is an open question to the operator (see the header); spike-only, for the
    # AVML check
    ssm = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }

  role       = aws_iam_role.node.name
  policy_arn = each.value
}

resource "aws_launch_template" "node" {
  name        = "${local.node_group_name}-test"
  description = "The Bottlerocket spike's node group ${local.node_group_name} (Phase 3 step 1.4)"
  user_data   = base64encode(local.bottlerocket_user_data)

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  private_dns_name_options {
    hostname_type = "resource-name"
  }

  # Bottlerocket: a small OS volume and a data volume for the containers
  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_type           = "gp3"
      volume_size           = 4
      encrypted             = true
      delete_on_termination = true
    }
  }

  block_device_mappings {
    device_name = "/dev/xvdb"
    ebs {
      volume_type           = "gp3"
      volume_size           = 20
      encrypted             = true
      delete_on_termination = true
    }
  }

  # Instances, volumes and interfaces launched by the node group take no provider
  # default tags, so the tag policy's values are set here
  dynamic "tag_specifications" {
    for_each = toset(["instance", "volume", "network-interface"])
    content {
      resource_type = tag_specifications.value
      tags          = merge(local.tags, { Name = local.node_group_name })
    }
  }
}

resource "aws_eks_node_group" "system" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = local.node_group_name
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = aws_subnet.private[*].id
  ami_type        = "BOTTLEROCKET_x86_64"
  release_version = var.bottlerocket_release_version
  instance_types  = ["t3.medium"]
  capacity_type   = "ON_DEMAND"

  scaling_config {
    desired_size = var.node_count
    min_size     = var.node_count
    max_size     = var.node_count
  }

  update_config {
    max_unavailable = 1
  }

  launch_template {
    id      = aws_launch_template.node.id
    version = aws_launch_template.node.latest_version
  }

  tags = { Name = local.node_group_name }

  depends_on = [
    aws_iam_role_policy_attachment.node,
    aws_eks_addon.vpc_cni,
    aws_eks_addon.kube_proxy,
    aws_eks_addon.pod_identity_agent,
    aws_route.private_nat,
    aws_route_table_association.private,
  ]
}
