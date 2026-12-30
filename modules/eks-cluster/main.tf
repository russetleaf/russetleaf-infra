# The EKS cluster of aws.russetleaf.dev (Phase 3 plan step 1.4, step 1.4 spec): the
# cluster rl-use1 on a Kubernetes version in standard support with the STANDARD
# upgrade policy, Secrets encrypted with a customer-managed key, the API endpoint
# public only to the main network's address and private for the nodes, access
# entries only (authentication mode API), and audit logging. The node group, the
# add-ons, Cilium, the access entries and the audit pipeline are in their own files.
#
# Not in this module (step 1.4 spec, Decisions):
# - decision 2 (isolated pods for WordPress), answered C, record pending (docs branch agent/p3-1.4-d2-record):
#   a dedicated node pool for WordPress, which is GitOps-side; none here;
# - decision 3 (GuardDuty EKS Protection, decided 2026-12-29: A) and decision 4
#   (Runtime Monitoring, decided 2026-12-29: B): nothing here, since GuardDuty's plans
#   are set in envs/security's GuardDuty policy.

data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

locals {
  account_id  = data.aws_caller_identity.current.account_id
  region      = data.aws_region.current.region
  name        = "rl-${var.site_code}"
  site_prefix = "rl-${var.site}"

  # The log group EKS writes control-plane logs to; created here first so its
  # retention is set before EKS creates it with none
  cluster_log_group = "/aws/eks/${local.name}/cluster"
}

# The cluster role rl-aws-eks-cluster, with the trust and the managed policy of AWS's
# "Amazon EKS cluster IAM role"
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
  name               = "${local.site_prefix}-eks-cluster"
  description        = "The EKS cluster ${local.name}'s role (Phase 3 step 1.4)"
  assume_role_policy = data.aws_iam_policy_document.cluster_trust.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

resource "aws_cloudwatch_log_group" "cluster" {
  # checkov:skip=CKV_AWS_338:Requirement: the log group is a transit copy (step 1.4 spec, "Audit logs"), and the year-long record is the copy in the Log Archive bucket under SSE-S3 (AES256) and Object Lock for 365 days, so a second year-long copy in the demo account would only add CloudWatch storage cost; used only for this log group, the cluster's /aws/eks/.../cluster group. Limits: the subscription filter ships every event to Log Archive through Firehose, reads need IAM in the demo account, and the group is destroyed with the stack
  # checkov:skip=CKV_AWS_158:Accepted deviation, step 1.4 spec decision 8 (decided 2026-12-29: A). Requirement: the log group is a transit copy kept 1 day at most, and the record is the year-long copy in Log Archive under that bucket's SSE-S3 encryption (AES256, envs/security/k8s-audit.tf) and Object Lock; used only for this 1-day copy. Limits: CloudWatch Logs encrypts it at rest with AES-256-GCM, reads need IAM in the demo account, the subscription filter ships every event to Log Archive, and the group is destroyed with the stack
  # Step 1.4 decision 8, decided 2026-12-29: A. CloudWatch Logs' own keys encrypt the
  # 1-day copy; no customer-managed key, and no input to choose one
  name              = local.cluster_log_group
  retention_in_days = 1
  tags              = var.tags
}

resource "aws_eks_cluster" "this" {
  # checkov:skip=CKV_AWS_38:Requirement: the on-premises runners and the workstation reach the API over the internet (ADR 1030; step 1.4 spec, "Endpoint"), and Checkov cannot see a variable's value; used only for the main network's /32 in var.public_access_cidrs. Limits: the variable's validation refuses 0.0.0.0/0, every caller is authenticated by IAM and authorized by access entries (ADR 1033), and the audit log records every call
  # checkov:skip=CKV_AWS_39:Requirement: the plan keeps the public endpoint for the on-premises runners and the workstation, which reach the API over the internet (ADR 1030); used only for callers from the main network's /32 (var.public_access_cidrs). Limits: private access is on for the nodes, the variable's validation refuses 0.0.0.0/0, every caller is authenticated by IAM and authorized by access entries (ADR 1033), and the audit log records every call
  # checkov:skip=CKV_AWS_37:Requirement: the plan and ADR 1033 require the audit log, the record of every API call, archived 1 year in Log Archive; the API server, authenticator, controller-manager and scheduler logs are operational and add CloudWatch ingestion cost in every demo; used only for this cluster's control-plane log types. Limits: the audit log type is always on (enabled_cluster_log_types = ["audit"]), and its subscription filter ships every event to Log Archive under Object Lock
  # checkov:skip=CKV_AWS_339:Requirement: Checkov 3.4.14's version list predates Kubernetes 1.37, which AWS lists in standard support until December 1, 2027 (read 2026-12-29), so the check misreads a supported version; used only for var.kubernetes_version on this cluster. Limits: the STANDARD upgrade policy and the version-age workflow keep the cluster in standard support
  name     = local.name
  version  = var.kubernetes_version
  role_arn = aws_iam_role.cluster.arn

  # The add-ons are all EKS add-ons, pinned in addons.tf, so EKS installs no
  # unmanaged copies of the VPC CNI, CoreDNS and kube-proxy first
  bootstrap_self_managed_addons = false

  # Standard support only: without it, a cluster made through the API defaults to
  # EXTENDED, at six times the hourly price (step 1.4 spec, facts checked)
  upgrade_policy {
    support_type = "STANDARD"
  }

  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = false
  }

  vpc_config {
    subnet_ids              = var.private_subnet_ids
    endpoint_private_access = true
    endpoint_public_access  = true
    # The main network's address only, supplied at plan time from outside the repo
    public_access_cidrs = var.public_access_cidrs
  }

  encryption_config {
    resources = ["secrets"]
    provider {
      key_arn = aws_kms_key.secrets.arn
    }
  }

  enabled_cluster_log_types = ["audit"]

  tags = merge(var.tags, { Name = local.name })

  depends_on = [
    aws_iam_role_policy_attachment.cluster,
    aws_cloudwatch_log_group.cluster,
  ]
}

# Karpenter's discovery tag on the cluster security group, which EKS creates and the
# managed nodes use, so that step 2.3's EC2NodeClass selects it with
# securityGroupSelectorTerms on karpenter.sh/discovery: rl-use1, the tag
# modules/vpc-network sets on the private subnets for subnetSelectorTerms (Karpenter,
# NodeClasses, v1.16). EKS creates the group, so the tag is a separate resource
resource "aws_ec2_tag" "cluster_security_group_karpenter_discovery" {
  resource_id = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  key         = "karpenter.sh/discovery"
  value       = aws_eks_cluster.this.name
}
