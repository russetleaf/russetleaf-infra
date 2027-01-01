# The managed node group rl-<site_code>-sys (step 1.4 spec, "Node group"): the system
# nodes for Karpenter, CoreDNS and the other system pods, across the private subnets,
# IMDSv2 required with a hop limit of 1, encrypted gp3 volumes, resource-based node
# names (the instance ID), and the kubelet settings of ADR 1034 (seccompDefault, a
# per-pod PID limit, hard eviction thresholds).
#
# The node operating system is var.node_os: Bottlerocket by default (decision 5 of the
# step 0.2 spec, answered B), pending a spike at the start of step 1.4, with Amazon
# Linux 2023 as the documented fallback if the spike fails. Both are built:
# Bottlerocket takes the kubelet settings as TOML settings
# (settings.kubernetes.seccomp-default, pod-pids-limit, eviction-hard), AL2023 as a
# nodeadm NodeConfig in MIME multipart user data; in both cases EKS merges them with
# its own, since the launch template names no AMI.
#
# Whether the node role carries AmazonSSMManagedInstanceCore is
# var.node_role_ssm_managed_instance_core, with no default; the root module sets it.
# Step 1.4 decision 11, answered B (2026-12-31): no SSM policy on the managed node
# group's role day to day, the control container on, and step 5.1c's detached policy
# attached only in an incident through the break-glass permission set; step 1.5
# decision 3 (answered A, 2026-12-31) covers Karpenter's node role only.

locals {
  node_group_name = "${local.name}-sys"

  ami_type = {
    AL2023       = "AL2023_x86_64_STANDARD"
    BOTTLEROCKET = "BOTTLEROCKET_x86_64"
  }

  # AL2023: one volume for the OS and the containers. Bottlerocket: a small OS
  # volume and a data volume for the containers (Bottlerocket's two-volume layout)
  block_devices = {
    AL2023 = [
      { device_name = "/dev/xvda", size = var.node_volume_size },
    ]
    BOTTLEROCKET = [
      { device_name = "/dev/xvda", size = 4 },
      { device_name = "/dev/xvdb", size = var.node_volume_size },
    ]
  }

  # ADR 1034's kubelet limits, the same values as envs/onprem's Talos nodes
  al2023_node_config = yamlencode({
    apiVersion = "node.eks.aws/v1alpha1"
    kind       = "NodeConfig"
    spec = {
      kubelet = {
        config = {
          seccompDefault = true
          podPidsLimit   = var.pod_pids_limit
          evictionHard   = var.eviction_hard
        }
      }
    }
  })

  # Joined line by line: a heredoc would indent the NodeConfig's later lines
  al2023_user_data = join("\n", [
    "MIME-Version: 1.0",
    "Content-Type: multipart/mixed; boundary=\"RUSSETLEAF\"",
    "",
    "--RUSSETLEAF",
    "Content-Type: application/node.eks.aws",
    "",
    "---",
    trimspace(local.al2023_node_config),
    "",
    "--RUSSETLEAF--",
    "",
  ])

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
      # Bottlerocket's control container runs the SSM agent: in this copy of the
      # module, on only when the node role carries the SSM policy. Step 1.4 decision
      # 11, answered B (2026-12-31), keeps it on with no policy; that is built in
      # russetleaf-infra #167's split of the module (step 1.5 decision 3, answered
      # A, 2026-12-31, covers Karpenter's node role only)
      "[settings.host-containers.control]",
      "enabled = ${var.node_role_ssm_managed_instance_core}",
      "",
    ],
  ))

  user_data = var.node_os == "AL2023" ? local.al2023_user_data : local.bottlerocket_user_data

  node_policies = merge(
    {
      worker   = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
      ecr_pull = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryPullOnly"
    },
    var.node_role_ssm_managed_instance_core ? { ssm = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore" } : {},
  )
}

# The node role rl-<site>-eks-node. AmazonEKS_CNI_Policy is not attached: the VPC
# CNI's aws-node has its own Pod Identity role (addons.tf; step 0.2 decision 2, A)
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
  name               = "${local.site_prefix}-eks-node"
  description        = "The managed node group ${local.node_group_name}'s nodes (Phase 3 step 1.4)"
  assume_role_policy = data.aws_iam_policy_document.node_trust.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = local.node_policies

  role       = aws_iam_role.node.name
  policy_arn = each.value
}

resource "aws_launch_template" "node" {
  name        = local.node_group_name
  description = "The managed node group ${local.node_group_name} (Phase 3 step 1.4)"

  # No image_id: EKS picks the EKS-optimized AMI of ami_type and merges user data
  user_data = base64encode(local.user_data)

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  # Node names are the instance ID (ADR 1041), not the IP address
  private_dns_name_options {
    hostname_type = "resource-name"
  }

  dynamic "block_device_mappings" {
    for_each = local.block_devices[var.node_os]
    content {
      device_name = block_device_mappings.value.device_name
      ebs {
        volume_type           = "gp3"
        volume_size           = block_device_mappings.value.size
        encrypted             = true
        delete_on_termination = true
      }
    }
  }

  dynamic "tag_specifications" {
    for_each = toset(["instance", "volume", "network-interface"])
    content {
      resource_type = tag_specifications.value
      tags          = merge(var.tags, { Name = local.node_group_name })
    }
  }

  tags = var.tags
}

resource "aws_eks_node_group" "system" {
  cluster_name    = aws_eks_cluster.this.name
  node_group_name = local.node_group_name
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = var.private_subnet_ids
  ami_type        = local.ami_type[var.node_os]
  # Pinned on Bottlerocket, so a node replacement never picks up an untested AMI;
  # on the AL2023 fallback, EKS's latest for the Kubernetes version
  release_version = var.node_os == "BOTTLEROCKET" ? var.bottlerocket_release_version : null
  instance_types  = var.node_instance_types
  capacity_type   = "ON_DEMAND"

  scaling_config {
    desired_size = var.node_count
    min_size     = var.node_count
    max_size     = var.node_count + 1
  }

  update_config {
    max_unavailable = 1
  }

  launch_template {
    id      = aws_launch_template.node.id
    version = aws_launch_template.node.latest_version
  }

  tags = merge(var.tags, { Name = local.node_group_name })

  # The VPC CNI, kube-proxy and the Pod Identity agent are in place before the first
  # node joins, so nodes become Ready and aws-node gets its credentials
  depends_on = [
    aws_iam_role_policy_attachment.node,
    aws_eks_addon.before_nodes,
  ]
}
