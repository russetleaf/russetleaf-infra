# The EKS cluster rl-use1 (Phase 3 plan step 1.4; step 1.4 spec), through the module
# eks-cluster: Kubernetes 1.37, the private and restricted public endpoint, Secrets
# encrypted with a customer-managed key, the audit log to Log Archive, the system
# managed node group rl-use1-sys of two Bottlerocket t3.medium nodes, the add-ons with
# Pod Identity, and Cilium in chaining mode with the VPC CNI.
#
# Decisions this root follows (decided, or pending where marked):
# - step 1.4 decision 1 (B): a managed node group with Karpenter and Cilium in
#   chaining mode, not EKS Auto Mode (ADR 3003);
# - step 1.4 decision 2 (C, decided 2026-12-29): a
#   dedicated node pool for WordPress (host pinning, NIST SP 800-190 4.3.4), the
#   Karpenter NodePool rl-use1-web with a taint only WordPress tolerates; it is
#   GitOps-side (step 2.3, russetleaf-gitops), so nothing is built for it here, and
#   there are no isolated (Nitro Sandbox) pods;
# - step 0.2 decision 5 (B): Bottlerocket nodes, the module's default node_os, pending
#   the spike at the start of step 1.4 (AL2023 the fallback);
# - step 1.4 decision 5 (B, decided 2026-12-29): the CI apply role, which calls
#   CreateCluster, is the cluster's creator; modules/eks-cluster gives it
#   kms:CreateGrant and kms:DescribeKey on the Secrets key, limited by
#   kms:CallerAccount and kms:ViaService eks.us-east-1.amazonaws.com;
# - step 1.4 decision 11 (B, answered 2026-12-31): AmazonSSMManagedInstanceCore off
#   the managed node group's role day to day, the same rule as step 1.5 decision 3
#   (A, answered 2026-12-31) for Karpenter's node role. B also keeps Bottlerocket's
#   control container on, so step 5.1c's detached policy, attached only in an
#   incident through the break-glass permission set, can reach a node; that is built
#   in russetleaf-infra #167's split of the module. On this branch's copy of
#   modules/eks-cluster the control container follows the SSM policy flag, so it is
#   OFF here until that split lands. No envs/aws test covers the rendered setting,
#   which the module does not expose.
#
# Decided on 2026-12-29 (step 1.4 spec, Decisions):
# - decision 4 (GuardDuty Runtime Monitoring, B: off, Falco only) and decision 3 (EKS
#   Protection, A) are organization settings in envs/security
#   (GuardDutyProtectionPlans), nothing in this root;
# - decision 6 (session-tag conditions in the Pod Identity roles' trust, A): built
#   into modules/eks-cluster and modules/eks-karpenter with no input;
# - decision 7 (the EBS CSI driver's managed policy, C): modules/eks-cluster attaches
#   AmazonEBSCSIDriverEKSClusterScopedPolicy only, with no input, and needs the add-on
#   at v1.58.0 or later (var.eks_addon_versions.ebs_csi_driver);
# - decision 8 (keys for the audit log's Firehose stream and log group, A):
#   built into modules/eks-cluster with no input to choose a customer-managed key;
#   the stream and the log group keep AWS-managed encryption (the input is removed on
#   the branch agent/p3-1.4-d8-audit-encryption-fix).
#
# Pending the operator (step 1.4 spec, Decisions), each default the spec's
# recommendation, labeled pending where it is set:
# - decision 9 (WireGuard): var.eks_wireguard_enabled, on (A, subject to the spike);
# - decision 10 (who administers the Secrets key): var.eks_key_administrator_arns, no
#   default; the root adds no role.

locals {
  # The CI apply role (step 1.1), which runs demo-up and demo-down. Built from the
  # account ID, so no ARN is committed
  demo_apply_role_arn = "arn:aws:iam::${var.aws_account_id}:role/rl-aws-github-demo-apply"

  # The apply role is a cluster admin: the same apply installs Cilium, Karpenter and
  # Argo CD, whose charts create CRDs, cluster roles and webhooks, which nothing
  # narrower than cluster-admin can create (step 1.4 spec, "Access entries")
  eks_cluster_admin_principal_arns = distinct(concat([local.demo_apply_role_arn], var.eks_cluster_admin_principal_arns))

  # The Secrets key's custodians are the input only: whether the apply role, whose
  # destroy schedules the key's deletion, is one of them is pending the operator
  # (step 1.4 decision 10)
  eks_key_administrator_arns = var.eks_key_administrator_arns

  # The apply role's sessions install Cilium, Karpenter and Argo CD, so they are
  # expected to create workloads and webhooks (the persistence alarms, audit.tf)
  eks_audit_expected_users = ["arn:aws:sts::*:assumed-role/rl-aws-github-demo-apply/*"]

  # The cluster's creator, given the grant on the Secrets key that CreateCluster needs
  # (step 1.4 decision 5, B)
  eks_cluster_creator_arns = [local.demo_apply_role_arn]

  # AmazonSSMManagedInstanceCore off the managed node group's role, as off Karpenter's
  # (step 1.4 decision 11, B, and step 1.5 decision 3, A, both answered 2026-12-31).
  # Bottlerocket's control container stays on through modules/eks-cluster's
  # node_control_container, default true, once the module's input split
  # (russetleaf-infra #123, #167) reaches this branch; until then this branch's copy
  # of the module ties the container to this value
  eks_node_role_ssm_managed_instance_core = false
}

module "eks" {
  source = "../../modules/eks-cluster"

  private_subnet_ids  = module.network.private_subnet_ids
  public_access_cidrs = var.eks_public_access_cidrs
  organization_id     = var.organization_id

  # PENDING step 1.4 decision 10
  key_administrator_arns = local.eks_key_administrator_arns
  # Step 1.4 decision 5 (B)
  cluster_creator_arns = local.eks_cluster_creator_arns

  node_role_ssm_managed_instance_core = local.eks_node_role_ssm_managed_instance_core

  addon_versions = {
    pod_identity_agent = var.eks_addon_versions.pod_identity_agent
    ebs_csi_driver     = var.eks_addon_versions.ebs_csi_driver
  }

  # PENDING step 1.4 decision 9 (default: recommendation A, subject to the spike)
  wireguard_enabled = var.eks_wireguard_enabled

  view_principal_arns          = var.eks_view_principal_arns
  edit_principal_arns          = var.eks_edit_principal_arns
  cluster_admin_principal_arns = local.eks_cluster_admin_principal_arns

  log_archive_bucket_arn = var.k8s_audit_bucket_arn
  audit_expected_users   = local.eks_audit_expected_users
  alarm_topic_arns       = var.security_alarm_topic_arns
}
