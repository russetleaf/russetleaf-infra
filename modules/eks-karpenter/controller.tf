# Karpenter's controller role rl-<site>-karpenter-controller (Phase 3 plan step 1.5,
# step 1.5 spec, "Controller role"), reached through EKS Pod Identity by the
# karpenter service account in kube-system (step 0.2 decision 2, A).
#
# The permissions are those of Karpenter's own reference policy for the pinned
# version (var.karpenter_version; the reference is the project's CloudFormation
# template, website/content/en/preview/getting-started/getting-started-with-karpenter/
# cloudformation.yaml at tag v1.16.0, read 2026-12-29), statement by statement, with
# its tag conditions narrowing them to this cluster
# (aws:RequestTag/kubernetes.io/cluster/<cluster>, aws:ResourceTag/karpenter.sh/nodepool)
# and iam:PassRole to the node role only. They are split into the reference's six
# managed policies, since together they exceed an inline policy's size limit.
#
# The Karpenter Helm release is not in this module (not asked for in this build);
# it comes with the root module that wires the cluster.

data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

locals {
  account_id  = data.aws_caller_identity.current.account_id
  region      = data.aws_region.current.region
  site_prefix = "rl-${var.site}"
  cluster_arn = "arn:aws:eks:${local.region}:${local.account_id}:cluster/${var.cluster_name}"

  cluster_tag = "kubernetes.io/cluster/${var.cluster_name}"
  ec2_arn     = "arn:aws:ec2:${local.region}"

  # The node role's and the queue's ARNs, built from their names so the policies are
  # known at plan time (and checked by the tests)
  node_role_arn = "arn:aws:iam::${local.account_id}:role/${local.node_name}"
  queue_arn     = "arn:aws:sqs:${local.region}:${local.account_id}:${local.queue_name}"
}

# Pending the operator: decision 6 of the step 1.4 spec (session-tag conditions in
# the Pod Identity roles' trust, which covers this role). var.pod_identity_trust_session_tags
# defaults to the recommendation, A: the trust also requires the session tags EKS Pod
# Identity sets for kube-system/karpenter on this cluster; false is B, aws:SourceOrgId
# only
locals {
  controller_trust_tags = var.pod_identity_trust_session_tags ? {
    "aws:RequestTag/eks-cluster-name"           = var.cluster_name
    "aws:RequestTag/kubernetes-namespace"       = "kube-system"
    "aws:RequestTag/kubernetes-service-account" = "karpenter"
  } : {}
}

data "aws_iam_policy_document" "controller_trust" {
  statement {
    sid     = "AllowEksAuthToAssumeRoleForPodIdentity"
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceOrgId"
      values   = [var.organization_id]
    }
    dynamic "condition" {
      for_each = local.controller_trust_tags
      content {
        test     = "StringEquals"
        variable = condition.key
        values   = [condition.value]
      }
    }
  }
}

resource "aws_iam_role" "controller" {
  name               = "${local.site_prefix}-karpenter-controller"
  description        = "Karpenter's controller on ${var.cluster_name}, through Pod Identity (Phase 3 step 1.5)"
  assume_role_policy = data.aws_iam_policy_document.controller_trust.json
  tags               = var.tags
}

resource "aws_eks_pod_identity_association" "controller" {
  cluster_name    = var.cluster_name
  namespace       = "kube-system"
  service_account = "karpenter"
  role_arn        = aws_iam_role.controller.arn
  tags            = var.tags
}

# NodeLifecyclePolicy
data "aws_iam_policy_document" "node_lifecycle" {
  statement {
    sid     = "AllowScopedEC2InstanceAccessActions"
    actions = ["ec2:RunInstances", "ec2:CreateFleet"]
    resources = [
      "${local.ec2_arn}::image/*",
      "${local.ec2_arn}::snapshot/*",
      "${local.ec2_arn}:*:security-group/*",
      "${local.ec2_arn}:*:subnet/*",
      "${local.ec2_arn}:*:capacity-reservation/*",
      "${local.ec2_arn}:*:placement-group/*",
    ]
  }

  statement {
    sid       = "AllowScopedEC2LaunchTemplateAccessActions"
    actions   = ["ec2:RunInstances", "ec2:CreateFleet"]
    resources = ["${local.ec2_arn}:*:launch-template/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  statement {
    sid     = "AllowScopedEC2InstanceActionsWithTags"
    actions = ["ec2:RunInstances", "ec2:CreateFleet", "ec2:CreateLaunchTemplate"]
    resources = [
      "${local.ec2_arn}:*:fleet/*",
      "${local.ec2_arn}:*:instance/*",
      "${local.ec2_arn}:*:volume/*",
      "${local.ec2_arn}:*:network-interface/*",
      "${local.ec2_arn}:*:launch-template/*",
      "${local.ec2_arn}:*:spot-instances-request/*",
    ]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.cluster_name]
    }
    condition {
      test     = "StringLike"
      variable = "aws:RequestTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  statement {
    sid     = "AllowScopedResourceCreationTagging"
    actions = ["ec2:CreateTags"]
    resources = [
      "${local.ec2_arn}:*:fleet/*",
      "${local.ec2_arn}:*:instance/*",
      "${local.ec2_arn}:*:volume/*",
      "${local.ec2_arn}:*:network-interface/*",
      "${local.ec2_arn}:*:launch-template/*",
      "${local.ec2_arn}:*:spot-instances-request/*",
    ]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.cluster_name]
    }
    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["RunInstances", "CreateFleet", "CreateLaunchTemplate"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:RequestTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  statement {
    sid       = "AllowScopedResourceTagging"
    actions   = ["ec2:CreateTags"]
    resources = ["${local.ec2_arn}:*:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
    condition {
      test     = "StringEqualsIfExists"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.cluster_name]
    }
    condition {
      test     = "ForAllValues:StringEquals"
      variable = "aws:TagKeys"
      values   = ["eks:eks-cluster-name", "karpenter.sh/nodeclaim", "Name"]
    }
  }

  statement {
    sid     = "AllowScopedDeletion"
    actions = ["ec2:TerminateInstances", "ec2:RebootInstances", "ec2:DeleteLaunchTemplate"]
    resources = [
      "${local.ec2_arn}:*:instance/*",
      "${local.ec2_arn}:*:launch-template/*",
    ]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  statement {
    sid       = "AllowScopedInstanceCapacityReservationModification"
    actions   = ["ec2:ModifyInstanceCapacityReservationAttributes"]
    resources = ["${local.ec2_arn}:*:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  statement {
    sid       = "AllowScopedReplaceRootVolume"
    actions   = ["ec2:CreateReplaceRootVolumeTask"]
    resources = ["${local.ec2_arn}:*:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  statement {
    sid       = "AllowCapacityReservationTargetForModification"
    actions   = ["ec2:ModifyInstanceCapacityReservationAttributes"]
    resources = ["${local.ec2_arn}:*:capacity-reservation/*"]
  }

  statement {
    sid     = "AllowReplaceRootVolumeResources"
    actions = ["ec2:CreateReplaceRootVolumeTask"]
    resources = [
      "${local.ec2_arn}::image/*",
      "${local.ec2_arn}:${local.account_id}:volume/*",
    ]
  }

  statement {
    sid       = "AllowScopedReplaceRootVolumeTaskWithTags"
    actions   = ["ec2:CreateReplaceRootVolumeTask"]
    resources = ["${local.ec2_arn}:${local.account_id}:replace-root-volume-task/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.cluster_name]
    }
    condition {
      test     = "StringLike"
      variable = "aws:RequestTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }

  statement {
    sid     = "AllowScopedReplaceRootVolumeTaskTagging"
    actions = ["ec2:CreateTags"]
    resources = [
      "${local.ec2_arn}:${local.account_id}:replace-root-volume-task/*",
      "${local.ec2_arn}:${local.account_id}:volume/*",
    ]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.cluster_name]
    }
    condition {
      test     = "StringEquals"
      variable = "ec2:CreateAction"
      values   = ["CreateReplaceRootVolumeTask"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:RequestTag/karpenter.sh/nodepool"
      values   = ["*"]
    }
  }
}

# IAMIntegrationPolicy
data "aws_iam_policy_document" "iam_integration" {
  # Pending the operator: decision 4 of the step 1.5 spec (see instance_profile_write)
  source_policy_documents = var.controller_instance_profile_write ? [data.aws_iam_policy_document.instance_profile_write.json] : []

  statement {
    sid       = "AllowPassingInstanceRole"
    actions   = ["iam:PassRole"]
    resources = [local.node_role_arn]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ec2.amazonaws.com"]
    }
  }
}

# Pending the operator: decision 4 of the step 1.5 spec (whether the controller keeps
# Karpenter's instance-profile permissions). The reference policy's three
# instance-profile write statements, added to IAMIntegrationPolicy only when
# var.controller_instance_profile_write is true (B). Its default, false, is the
# recommendation (A): the EC2NodeClass names the pre-made instance profile, so
# Karpenter does not manage instance profiles, and iam:GetInstanceProfile and
# iam:ListInstanceProfiles (ResourceDiscoveryPolicy) stay
data "aws_iam_policy_document" "instance_profile_write" {
  statement {
    sid       = "AllowScopedInstanceProfileCreationActions"
    actions   = ["iam:CreateInstanceProfile"]
    resources = ["arn:aws:iam::${local.account_id}:instance-profile/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.cluster_name]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/topology.kubernetes.io/region"
      values   = [local.region]
    }
    condition {
      test     = "StringLike"
      variable = "aws:RequestTag/karpenter.k8s.aws/ec2nodeclass"
      values   = ["*"]
    }
  }

  statement {
    sid       = "AllowScopedInstanceProfileTagActions"
    actions   = ["iam:TagInstanceProfile"]
    resources = ["arn:aws:iam::${local.account_id}:instance-profile/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/topology.kubernetes.io/region"
      values   = [local.region]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/eks:eks-cluster-name"
      values   = [var.cluster_name]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/topology.kubernetes.io/region"
      values   = [local.region]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.k8s.aws/ec2nodeclass"
      values   = ["*"]
    }
    condition {
      test     = "StringLike"
      variable = "aws:RequestTag/karpenter.k8s.aws/ec2nodeclass"
      values   = ["*"]
    }
  }

  statement {
    sid       = "AllowScopedInstanceProfileActions"
    actions   = ["iam:AddRoleToInstanceProfile", "iam:RemoveRoleFromInstanceProfile", "iam:DeleteInstanceProfile"]
    resources = ["arn:aws:iam::${local.account_id}:instance-profile/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/${local.cluster_tag}"
      values   = ["owned"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/topology.kubernetes.io/region"
      values   = [local.region]
    }
    condition {
      test     = "StringLike"
      variable = "aws:ResourceTag/karpenter.k8s.aws/ec2nodeclass"
      values   = ["*"]
    }
  }
}

# EKSIntegrationPolicy
data "aws_iam_policy_document" "eks_integration" {
  statement {
    sid       = "AllowAPIServerEndpointDiscovery"
    actions   = ["eks:DescribeCluster"]
    resources = [local.cluster_arn]
  }
}

# InterruptionPolicy
data "aws_iam_policy_document" "interruption" {
  statement {
    sid       = "AllowInterruptionQueueActions"
    actions   = ["sqs:DeleteMessage", "sqs:GetQueueUrl", "sqs:ReceiveMessage"]
    resources = [local.queue_arn]
  }
}

# ZonalShiftPolicy
data "aws_iam_policy_document" "zonal_shift" {
  # checkov:skip=CKV_AWS_356:arc-zonal-shift:GetManagedResource is read-only and limited to this cluster by the arc-zonal-shift:ResourceIdentifier condition, as Karpenter's reference policy has it
  statement {
    sid       = "AllowZonalShiftStatusReadOnly"
    actions   = ["arc-zonal-shift:GetManagedResource"]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "arc-zonal-shift:ResourceIdentifier"
      values   = [local.cluster_arn]
    }
  }
}

# ResourceDiscoveryPolicy
data "aws_iam_policy_document" "resource_discovery" {
  # checkov:skip=CKV_AWS_356:The EC2 Describe actions, pricing:GetProducts and iam:ListInstanceProfiles support no resource-level permissions; they are read-only and the Describe actions are limited to the cluster's Region, as Karpenter's reference policy has them
  statement {
    sid = "AllowRegionalReadActions"
    actions = [
      "ec2:DescribeCapacityReservations",
      "ec2:DescribeImages",
      "ec2:DescribeInstances",
      "ec2:DescribeInstanceStatus",
      "ec2:DescribeInstanceTypeOfferings",
      "ec2:DescribeInstanceTypes",
      "ec2:DescribeLaunchTemplates",
      "ec2:DescribePlacementGroups",
      "ec2:DescribeReplaceRootVolumeTasks",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSnapshots",
      "ec2:DescribeSpotPriceHistory",
      "ec2:DescribeSubnets",
    ]
    resources = ["*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [local.region]
    }
  }

  statement {
    sid       = "AllowSSMReadActions"
    actions   = ["ssm:GetParameter"]
    resources = ["arn:aws:ssm:${local.region}::parameter/aws/service/*"]
  }

  statement {
    sid       = "AllowPricingReadActions"
    actions   = ["pricing:GetProducts"]
    resources = ["*"]
  }

  statement {
    sid       = "AllowUnscopedInstanceProfileListAction"
    actions   = ["iam:ListInstanceProfiles"]
    resources = ["*"]
  }

  statement {
    sid       = "AllowInstanceProfileReadActions"
    actions   = ["iam:GetInstanceProfile"]
    resources = ["arn:aws:iam::${local.account_id}:instance-profile/*"]
  }
}

locals {
  controller_policies = {
    node-lifecycle     = data.aws_iam_policy_document.node_lifecycle.json
    iam-integration    = data.aws_iam_policy_document.iam_integration.json
    eks-integration    = data.aws_iam_policy_document.eks_integration.json
    interruption       = data.aws_iam_policy_document.interruption.json
    zonal-shift        = data.aws_iam_policy_document.zonal_shift.json
    resource-discovery = data.aws_iam_policy_document.resource_discovery.json
  }
}

resource "aws_iam_policy" "controller" {
  for_each = local.controller_policies

  name        = "${local.site_prefix}-karpenter-controller-${each.key}"
  description = "Karpenter ${var.karpenter_version} reference policy (${each.key}) for ${var.cluster_name} (Phase 3 step 1.5)"
  policy      = each.value
  tags        = var.tags
}

resource "aws_iam_role_policy_attachment" "controller" {
  for_each = local.controller_policies

  role       = aws_iam_role.controller.name
  policy_arn = aws_iam_policy.controller[each.key].arn
}
