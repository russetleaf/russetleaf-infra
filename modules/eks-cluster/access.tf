# Access entries (ADR 1033, step 1.4 spec, "Access entries"): authentication mode API
# only, the creator's automatic admin access off (main.tf), and the IAM Identity
# Center permission-set roles mapped to EKS access policies at cluster scope: view,
# edit and cluster-admin, plus the CI apply role as cluster-admin. The apply role
# needs cluster-admin because the same apply installs cluster-wide components
# through the Helm provider (Cilium here, Karpenter in step 1.5, Argo CD in step 1.8),
# which create CRDs, cluster roles and webhooks; it is used only by envs/aws's apply
# jobs, and its trust and the audit log limit it. The managed node group's role gets
# its EC2_LINUX entry from EKS itself.

locals {
  access_policy_arn = {
    view          = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"
    edit          = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"
    cluster-admin = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  }

  # Principal ARN => access level; a principal in more than one list is refused by
  # the variables' validation
  access_entries = merge(
    { for arn in var.view_principal_arns : arn => "view" },
    { for arn in var.edit_principal_arns : arn => "edit" },
    { for arn in var.cluster_admin_principal_arns : arn => "cluster-admin" },
  )
}

resource "aws_eks_access_entry" "this" {
  for_each = local.access_entries

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = each.key
  type          = "STANDARD"
  tags          = var.tags
}

resource "aws_eks_access_policy_association" "this" {
  for_each = local.access_entries

  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_eks_access_entry.this[each.key].principal_arn
  policy_arn    = local.access_policy_arn[each.value]

  access_scope {
    type = "cluster"
  }
}
