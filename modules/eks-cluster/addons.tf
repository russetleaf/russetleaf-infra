# The EKS add-ons (step 1.4 spec, "Add-ons" and "Pod AWS access"), each version
# pinned in var.addon_versions and watched by the version-age workflow:
# - before the nodes: the VPC CNI (its own network policy enforcement off, since
#   Cilium enforces policies), kube-proxy and the Pod Identity agent;
# - after Cilium: CoreDNS and the EBS CSI driver, so their pods start under Cilium
#   and need no restart (Cilium's chaining page: the chaining configuration "will
#   not apply to any pod that is already running in the cluster").
#
# Every add-on that calls AWS uses EKS Pod Identity with its own role (decision 2 of
# the step 0.2 spec, decided 2026-12-29: A), trusted by pods.eks.amazonaws.com with
# aws:SourceOrgId and the session tags of its own workload (decision 6 of the step 1.4
# spec, decided 2026-12-29: A): the VPC CNI's aws-node as rl-<site>-eks-vpc-cni and the
# EBS CSI controller as rl-<site>-eks-ebs-csi. No IAM OIDC provider is created.
#
# The EBS CSI driver's role gets AmazonEBSCSIDriverEKSClusterScopedPolicy (decision 7
# of the step 1.4 spec, decided 2026-12-29: C), AWS's policy "for cluster-scoped
# isolation": the driver manages only volumes and snapshots tagged
# ebs.csi.aws.com/cluster-name with its principal's eks-cluster-name session tag,
# which Pod Identity sets, and attaches only to instances tagged with the cluster's
# name. The add-on is at v1.58.0 or later (var.addon_versions) and sets
# controller.k8sTagClusterId to the cluster's name, so its volumes carry that tag. The
# broader AmazonEBSCSIDriverPolicy and AmazonEBSCSIDriverPolicyV2 are never attached:
# "keeping both attached will result in the broader permissions" (the driver's issue
# 2918).

locals {
  # Add-on name => the service account and the AWS managed policy of its Pod
  # Identity role, for the add-ons that call AWS
  pod_identity_addons = {
    vpc-cni = {
      role_suffix     = "vpc-cni"
      service_account = "aws-node"
      policy_arn      = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
    }
    aws-ebs-csi-driver = {
      role_suffix     = "ebs-csi"
      service_account = "ebs-csi-controller-sa"
      # Decision 7 of the step 1.4 spec, decided C (see the header); the ARN from
      # AWS's managed policy reference, not under service-role/
      policy_arn = "arn:aws:iam::aws:policy/AmazonEBSCSIDriverEKSClusterScopedPolicy"
    }
  }

  # Decision 6 of the step 1.4 spec, decided 2026-12-29: A. Add-on name => the session
  # tags its role's trust requires, which EKS Pod Identity sets on every session: the
  # cluster, kube-system and its service account
  pod_identity_trust_tags = {
    for k, v in local.pod_identity_addons : k => tomap({
      "aws:RequestTag/eks-cluster-name"           = local.name
      "aws:RequestTag/kubernetes-namespace"       = "kube-system"
      "aws:RequestTag/kubernetes-service-account" = v.service_account
    })
  }

  addons_before_nodes = {
    vpc-cni = {
      version = var.addon_versions.vpc_cni
      # Cilium enforces network policies (ADR 3003)
      configuration_values = jsonencode({ enableNetworkPolicy = "false" })
    }
    kube-proxy = {
      version              = var.addon_versions.kube_proxy
      configuration_values = null
    }
    eks-pod-identity-agent = {
      version              = var.addon_versions.pod_identity_agent
      configuration_values = null
    }
  }

  addons_after_cilium = {
    coredns = {
      version              = var.addon_versions.coredns
      configuration_values = null
    }
    aws-ebs-csi-driver = {
      version = var.addon_versions.ebs_csi_driver
      # Decision 7, decided C: the volumes' ebs.csi.aws.com/cluster-name tag, which
      # the cluster-scoped policy requires
      configuration_values = jsonencode({ controller = { k8sTagClusterId = local.name } })
    }
  }
}

# Each role's trust: Pod Identity within the Organization, plus the session-tag
# conditions of local.pod_identity_trust_tags (decision 6, decided A)
data "aws_iam_policy_document" "pod_identity_trust" {
  for_each = local.pod_identity_addons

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
      for_each = local.pod_identity_trust_tags[each.key]
      content {
        test     = "StringEquals"
        variable = condition.key
        values   = [condition.value]
      }
    }
  }
}

resource "aws_iam_role" "addon" {
  for_each = local.pod_identity_addons

  name               = "${local.site_prefix}-eks-${each.value.role_suffix}"
  description        = "Pod Identity role of the ${each.key} add-on's ${each.value.service_account} on ${local.name} (Phase 3 step 1.4)"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust[each.key].json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "addon" {
  for_each = local.pod_identity_addons

  role       = aws_iam_role.addon[each.key].name
  policy_arn = each.value.policy_arn
}

resource "aws_eks_addon" "before_nodes" {
  for_each = local.addons_before_nodes

  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = each.key
  addon_version               = each.value.version
  configuration_values        = each.value.configuration_values
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  dynamic "pod_identity_association" {
    for_each = contains(keys(local.pod_identity_addons), each.key) ? [each.key] : []
    content {
      role_arn        = aws_iam_role.addon[pod_identity_association.value].arn
      service_account = local.pod_identity_addons[pod_identity_association.value].service_account
    }
  }

  tags = var.tags

  depends_on = [aws_iam_role_policy_attachment.addon]
}

resource "aws_eks_addon" "after_cilium" {
  for_each = local.addons_after_cilium

  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = each.key
  addon_version               = each.value.version
  configuration_values        = each.value.configuration_values
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  dynamic "pod_identity_association" {
    for_each = contains(keys(local.pod_identity_addons), each.key) ? [each.key] : []
    content {
      role_arn        = aws_iam_role.addon[pod_identity_association.value].arn
      service_account = local.pod_identity_addons[pod_identity_association.value].service_account
    }
  }

  tags = var.tags

  depends_on = [
    aws_iam_role_policy_attachment.addon,
    helm_release.cilium,
  ]
}
