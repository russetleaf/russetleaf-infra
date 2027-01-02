# The spike's cluster rl-use1 (the step 1.4 spec's name), as modules/eks-cluster
# builds it where the pass criteria depend on it: Kubernetes 1.37 with the STANDARD
# upgrade policy, authentication mode API with the creator's admin access off, the
# public endpoint limited to the main network's /32 with private access on, and the
# add-ons installed by EKS with the VPC CNI on Pod Identity (decision 2 of the step 0.2
# spec, A). Left out, because no criterion needs them and the cluster lives for one
# sitting with no data: the view and edit access entries and the EBS CSI driver (the
# agent's choices); and, pending the operator, audit logging (the step 1.4 spec's
# spike decision 1) and the customer-managed Secrets key (spike decision 2), each
# built as its option A until answered.

data "aws_caller_identity" "current" {}

# The operator's Identity Center role (the issuer of the current session), mapped to
# cluster-admin so the spike's Helm and kubectl steps can install Cilium, Falco and
# kube-bench, which create cluster roles and DaemonSets
data "aws_iam_session_context" "current" {
  arn = data.aws_caller_identity.current.arn
}

data "aws_iam_policy_document" "cluster_trust" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "cluster" {
  name               = "rl-aws-eks-cluster-test"
  description        = "The Bottlerocket spike's EKS cluster role (Phase 3 step 1.4); destroyed with the spike"
  assume_role_policy = data.aws_iam_policy_document.cluster_trust.json
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_eks_cluster" "this" {
  # checkov:skip=CKV_AWS_37:Pending the operator (step 1.4 spec, spike decision 1, built as option A): a throwaway cluster for one sitting; audit logging and its Log Archive pipeline are step 1.4's, in modules/eks-cluster
  # checkov:skip=CKV_AWS_58:Pending the operator (step 1.4 spec, spike decision 2, built as option A): a throwaway cluster that holds no Secrets of value; the customer-managed Secrets key is step 1.4's, in modules/eks-cluster
  # checkov:skip=CKV_AWS_38:The public endpoint admits only var.public_access_cidrs, whose validation accepts /32 addresses only (the main network's); Checkov cannot see a variable's value
  # checkov:skip=CKV_AWS_39:The operator's workstation reaches the API from the main network's /32, as in the step 1.4 spec ("Endpoint"); every caller is authenticated by IAM and authorized by access entries
  # checkov:skip=CKV_AWS_339:Checkov 3.4.14's version list predates Kubernetes 1.37, which AWS lists in standard support until December 1, 2027 (step 1.4 spec, read 2026-12-29)
  name     = local.name
  version  = var.kubernetes_version
  role_arn = aws_iam_role.cluster.arn

  bootstrap_self_managed_addons = false

  upgrade_policy {
    support_type = "STANDARD"
  }

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = false
  }

  vpc_config {
    subnet_ids              = aws_subnet.private[*].id
    endpoint_private_access = true
    endpoint_public_access  = true
    public_access_cidrs     = var.public_access_cidrs
  }

  tags = { Name = local.name }

  depends_on = [aws_iam_role_policy_attachment.cluster]
}

resource "aws_eks_access_entry" "operator" {
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = data.aws_iam_session_context.current.issuer_arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "operator" {
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_eks_access_entry.operator.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

# The VPC CNI's aws-node on EKS Pod Identity (decision 2 of the step 0.2 spec, A), so
# the node role does not carry the CNI's permissions
#
# PENDING the operator: this trust checks aws:SourceOrgId only, which is option B of
# step 1.4 decision 6; that decision was answered A (the session tags eks-cluster-name,
# kubernetes-namespace and kubernetes-service-account required too) for the cluster's
# own Pod Identity roles, and named those roles only. Whether a spike role's trust
# follows it is a choice about a credential, the same question as the step 1.6 spec's
# "Pending decisions 2026-12-29: the RDS IAM spike's access to the secrets key",
# decision 3 of 3, for spikes/rds-iam; not recorded as accepted. Briefed for this
# role as decision 5 of 5 of the step 1.4 spec's pending decisions on the spike's
# security settings (russetleaf-docs #1079), recommended B.
data "aws_iam_policy_document" "pod_identity_trust" {
  statement {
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
  }
}

resource "aws_iam_role" "vpc_cni" {
  name               = "rl-aws-eks-vpc-cni-test"
  description        = "The Bottlerocket spike's VPC CNI (aws-node) through EKS Pod Identity; destroyed with the spike"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
}

resource "aws_iam_role_policy_attachment" "vpc_cni" {
  role       = aws_iam_role.vpc_cni.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

# Before the nodes: the VPC CNI (its own network policy enforcement off, since Cilium
# enforces policies), kube-proxy and the Pod Identity agent
resource "aws_eks_addon" "pod_identity_agent" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "eks-pod-identity-agent"
  addon_version               = var.addon_versions.pod_identity_agent
  resolve_conflicts_on_create = "OVERWRITE"
}

resource "aws_eks_addon" "kube_proxy" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "kube-proxy"
  addon_version               = var.addon_versions.kube_proxy
  resolve_conflicts_on_create = "OVERWRITE"
}

resource "aws_eks_addon" "vpc_cni" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "vpc-cni"
  addon_version               = var.addon_versions.vpc_cni
  resolve_conflicts_on_create = "OVERWRITE"
  configuration_values        = jsonencode({ enableNetworkPolicy = "false" })

  pod_identity_association {
    role_arn        = aws_iam_role.vpc_cni.arn
    service_account = "aws-node"
  }

  depends_on = [
    aws_eks_addon.pod_identity_agent,
    aws_iam_role_policy_attachment.vpc_cni,
  ]
}

# After Cilium: CoreDNS, so its pods start under Cilium (Cilium's chaining page: the
# chaining configuration does not apply to pods already running)
resource "aws_eks_addon" "coredns" {
  cluster_name                = aws_eks_cluster.this.name
  addon_name                  = "coredns"
  addon_version               = var.addon_versions.coredns
  resolve_conflicts_on_create = "OVERWRITE"

  depends_on = [helm_release.cilium]
}
