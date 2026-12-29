variable "state_passphrase" {
  description = "Encrypts the state and saved plans (ADR 1054): the Bitwarden item \"OpenTofu russetleaf - state passphrase\", passed as TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 64
    error_message = "The state passphrase is the 64-character one from Bitwarden."
  }
}

variable "aws_account_id" {
  description = "russetleaf-aws's account ID; kept out of Git, in aws.auto.tfvars (aws.auto.tfvars.example), or in CI's variables."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "An AWS account ID is 12 digits."
  }
}

variable "log_archive_bucket_arn" {
  description = "The Log Archive bucket that receives the flow logs and Resolver query logs: envs/security's output network_logs_bucket_arn (arn:aws:s3:::rl-org-network-logs-<suffix>)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:s3:::rl-org-network-logs-[a-z0-9]{8}$", var.log_archive_bucket_arn))
    error_message = "log_archive_bucket_arn is envs/security's network_logs_bucket_arn, arn:aws:s3:::rl-org-network-logs-<suffix>."
  }
}

variable "dns_firewall_managed_threat_list_ids" {
  description = "The IDs of AWS's managed domain lists AWSManagedDomainsMalwareDomainList and AWSManagedDomainsBotnetCommandandControl in us-east-1, keyed by those names (aws route53resolver list-firewall-domain-lists); the module checks each ID against its name (step 1.3 decision 5, C)."
  type        = map(string)
}

variable "dns_firewall_mode" {
  description = "What DNS Firewall does with a lookup outside the allow-list: ALERT for the first demo, while the Resolver query logs show whether dns-allowed-domains.txt is complete, then BLOCK (plan step 1.3). The switch is a pull request that changes this default."
  type        = string
  default     = "ALERT"

  validation {
    condition     = contains(["ALERT", "BLOCK"], var.dns_firewall_mode)
    error_message = "The DNS Firewall mode is ALERT or BLOCK."
  }
}

# The EKS cluster (Phase 3 step 1.4), Karpenter (step 1.5) and Argo CD (step 1.8).
# Values that hold an account ID, an Organization ID or the main network's address are
# kept out of Git, in aws.auto.tfvars (aws.auto.tfvars.example), or in CI's variables.

variable "organization_id" {
  description = "The AWS Organization's ID (o-...), the aws:SourceOrgId condition in the Pod Identity roles' trust (modules/eks-cluster, eks-karpenter); kept out of Git."
  type        = string

  validation {
    condition     = can(regex("^o-[a-z0-9]{10,32}$", var.organization_id))
    error_message = "The Organization ID has the form o-<10 to 32 lowercase letters or digits>."
  }
}

variable "eks_public_access_cidrs" {
  description = "The addresses allowed to reach the cluster's public API endpoint: the main network's address as a /32 (step 1.4 spec, \"Endpoint\"); kept out of Git."
  type        = list(string)

  validation {
    condition = length(var.eks_public_access_cidrs) > 0 && alltrue([
      for c in var.eks_public_access_cidrs : can(cidrhost(c, 0)) && c != "0.0.0.0/0"
    ])
    error_message = "eks_public_access_cidrs lists at least one valid IPv4 CIDR and never 0.0.0.0/0."
  }
}

variable "k8s_audit_bucket_arn" {
  description = "The Log Archive bucket for Kubernetes audit logs: envs/security's k8s_audit bucket (arn:aws:s3:::rl-org-k8s-audit-<suffix>), which the cluster's audit log reaches through Firehose under the prefix rl-aws/."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:s3:::rl-org-k8s-audit-[a-z0-9]{8}$", var.k8s_audit_bucket_arn))
    error_message = "k8s_audit_bucket_arn is envs/security's Kubernetes audit bucket, arn:aws:s3:::rl-org-k8s-audit-<suffix>."
  }
}

variable "security_alarm_topic_arns" {
  description = "The SNS topics the audit log's persistence alarms notify: the alerting module's security topic (step 1.7); kept out of Git, since the ARNs hold the account ID."
  type        = list(string)

  validation {
    condition     = alltrue([for a in var.security_alarm_topic_arns : can(regex("^arn:aws:sns:us-east-1:[0-9]{12}:[A-Za-z0-9_-]+$", a))])
    error_message = "security_alarm_topic_arns lists SNS topic ARNs in us-east-1."
  }
}

variable "eks_addon_versions" {
  description = "The EKS Pod Identity agent's and EBS CSI driver's add-on versions for Kubernetes 1.37, which AWS publishes only through `aws eks describe-addon-versions --kubernetes-version 1.37 --addon-name <name>`; the other add-ons' versions are modules/eks-cluster's defaults. No default: read with credentials and committed as a default before the first demo-up."
  type = object({
    pod_identity_agent = string
    ebs_csi_driver     = string
  })

  validation {
    condition     = can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+-eksbuild\\.[0-9]+$", var.eks_addon_versions.pod_identity_agent)) && can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+-eksbuild\\.[0-9]+$", var.eks_addon_versions.ebs_csi_driver))
    error_message = "Each add-on version has the form v<major>.<minor>.<patch>-eksbuild.<n>."
  }
}

variable "eks_view_principal_arns" {
  description = "The view permission set's role in russetleaf-aws (aws-reserved/sso.amazonaws.com/AWSReservedSSO_...), mapped to AmazonEKSViewPolicy (ADR 1033); kept out of Git."
  type        = list(string)
  default     = []
}

variable "eks_edit_principal_arns" {
  description = "The edit permission set's role in russetleaf-aws, mapped to AmazonEKSEditPolicy (ADR 1033); kept out of Git."
  type        = list(string)
  default     = []
}

variable "eks_cluster_admin_principal_arns" {
  description = "The cluster-admin permission set's role in russetleaf-aws, mapped to AmazonEKSClusterAdminPolicy (ADR 1033) beside the CI apply role rl-aws-github-demo-apply, which the root adds itself; also the operator's session role while step 1.1 decision 2 has the build run from it. Kept out of Git."
  type        = list(string)
  default     = []
}

# Who administers the Secrets key is a credential's permissions, so the operator
# decides it: no default, and the root adds no role of its own. Whether the CI apply
# role is among them, so that demo-down's destroy can schedule the key's deletion, is
# pending the operator (decision 10 of the step 1.4 spec).
variable "eks_key_administrator_arns" {
  description = "The custodians of the cluster's Secrets key, who administer it and never use it: IAM roles, never the account root. No default; whether the CI apply role rl-aws-github-demo-apply is one of them is PENDING step 1.4 decision 10. Kept out of Git."
  type        = list(string)

  validation {
    condition     = length(var.eks_key_administrator_arns) > 0
    error_message = "eks_key_administrator_arns names at least one custodian of the Secrets key."
  }
}

# Decision 5 of the step 1.4 spec (the cluster creator's grant on the Secrets key),
# decided 2026-12-29: B. The creator is the CI apply role, which calls CreateCluster;
# caller-account (A) is the fallback if the first apply shows the grant does not come
# through EKS.
variable "eks_cluster_creator_grant" {
  description = "Step 1.4 decision 5, decided B (via-eks). The CI apply role's grant on the Secrets key for CreateCluster: via-eks (B), caller-account (A, the fallback) or none (C), as modules/eks-cluster's cluster_creator_grant."
  type        = string
  default     = "via-eks"
}

# Pending the operator: decision 9 of the step 1.4 spec (WireGuard between the EKS nodes
# with Cilium in chaining mode; cryptography). The default is pending: the
# recommendation A, subject to the spike.
variable "eks_wireguard_enabled" {
  description = "PENDING step 1.4 decision 9; the default is pending, recommendation A, subject to the spike. Whether Cilium encrypts traffic between the nodes with WireGuard."
  type        = bool
  default     = true
}
