variable "site_code" {
  description = "The Region's site code from the naming convention: the cluster is rl-<site_code> and its managed node group rl-<site_code>-sys (naming convention)."
  type        = string
  default     = "use1"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.site_code))
    error_message = "The site code is lowercase letters and digits only."
  }
}

variable "site" {
  description = "The site's code, the scope of the IAM roles, the Secrets key alias and the Firehose stream (rl-<site>-eks-<purpose>), and the audit log's prefix in the Log Archive bucket (rl-<site>/)."
  type        = string
  default     = "aws"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.site))
    error_message = "The site code is lowercase letters and digits only."
  }
}

variable "kubernetes_version" {
  description = "The cluster's Kubernetes minor version: the latest in EKS standard support, as AWS recommends (1.37 on 2026-12-29, standard support until December 1, 2027)."
  type        = string
  default     = "1.37"

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.kubernetes_version))
    error_message = "The Kubernetes version is a minor version such as 1.37."
  }
}

variable "private_subnet_ids" {
  description = "The private subnets of modules/network, for the cluster's network interfaces and the nodes."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "EKS needs subnets in at least two Availability Zones."
  }
}

variable "public_access_cidrs" {
  description = "The addresses allowed to reach the public API endpoint: the main network's address as a /32. Supplied at plan and apply time from outside the repo and never committed (step 1.4 spec, \"Endpoint\")."
  type        = list(string)

  validation {
    condition = length(var.public_access_cidrs) > 0 && alltrue([
      for c in var.public_access_cidrs : can(cidrhost(c, 0)) && c != "0.0.0.0/0"
    ])
    error_message = "public_access_cidrs must list at least one valid IPv4 CIDR and never 0.0.0.0/0."
  }
}

variable "organization_id" {
  description = "The AWS Organization's ID, the aws:SourceOrgId condition in the Pod Identity roles' trust. Supplied by the root module (for example from data.aws_organizations_organization), never committed."
  type        = string

  validation {
    condition     = can(regex("^o-[a-z0-9]{10,32}$", var.organization_id))
    error_message = "The Organization ID has the form o-<10 to 32 lowercase letters or digits>."
  }
}

variable "key_administrator_arns" {
  description = "The key custodians, who administer the Secrets key but never use it: IAM roles, never the account root. Whether the CI apply role, whose destroy at demo-down schedules the key's deletion, is one of them is pending the operator (decision 10 of the step 1.4 spec)."
  type        = list(string)

  validation {
    condition = length(var.key_administrator_arns) > 0 && alltrue([
      for a in var.key_administrator_arns :
      can(regex("^arn:aws:iam::[0-9]{12}:(role|user)/", a)) && !endswith(a, ":root")
    ])
    error_message = "key_administrator_arns must name at least one IAM role or user ARN, and never the account root (:root)."
  }
}

variable "cluster_creator_arns" {
  description = "The principals that call CreateCluster (the CI apply role), given kms:CreateGrant and kms:DescribeKey on the Secrets key as AWS requires, in the form cluster_creator_grant sets (kms.tf)."
  type        = list(string)
  nullable    = false

  validation {
    condition = length(var.cluster_creator_arns) > 0 && alltrue([
      for a in var.cluster_creator_arns :
      can(regex("^arn:aws:iam::[0-9]{12}:role/", a))
    ])
    error_message = "cluster_creator_arns names at least one IAM role ARN."
  }
}

variable "cluster_creator_grant" {
  description = "PENDING the operator, decision 5 of the step 1.4 spec; the default is the recommendation, B. The creator's grant on the Secrets key: via-eks (B: kms:CallerAccount and kms:ViaService eks.<region>.amazonaws.com), caller-account (A: kms:CallerAccount only) or none (C: no CreatorGrants statement)."
  type        = string
  default     = "via-eks"

  validation {
    condition     = contains(["via-eks", "caller-account", "none"], var.cluster_creator_grant)
    error_message = "cluster_creator_grant is via-eks, caller-account or none."
  }
}

variable "pod_identity_trust_session_tags" {
  description = "PENDING the operator, decision 6 of the step 1.4 spec; the default is the recommendation, A. Whether each Pod Identity role's trust also requires the session tags eks-cluster-name, kubernetes-namespace and kubernetes-service-account of the workload it is for (true, A), or trusts by aws:SourceOrgId only (false, B)."
  type        = bool
  default     = true
}

variable "ebs_csi_driver_policy" {
  description = "PENDING the operator, decision 7 of the step 1.4 spec; the default is the recommendation, A. The EBS CSI driver role's AWS managed policy: AmazonEBSCSIDriverPolicyV2 (A, tag-based scoping) or AmazonEBSCSIDriverPolicy (B, no tag-based restrictions)."
  type        = string
  default     = "AmazonEBSCSIDriverPolicyV2"

  validation {
    condition     = contains(["AmazonEBSCSIDriverPolicyV2", "AmazonEBSCSIDriverPolicy"], var.ebs_csi_driver_policy)
    error_message = "ebs_csi_driver_policy is AmazonEBSCSIDriverPolicyV2 or AmazonEBSCSIDriverPolicy."
  }
}

variable "audit_log_encryption" {
  description = "PENDING the operator, decision 8 of the step 1.4 spec (cryptography); the default is the recommendation, A. The encryption of the audit log's CloudWatch log group and Firehose stream: aws-managed (A: CloudWatch Logs' own keys and a Firehose AWS-owned key). Option B, a customer-managed key alias/rl-<site>-eks-audit, is not built and is refused until the operator chooses it."
  type        = string
  default     = "aws-managed"

  validation {
    condition     = var.audit_log_encryption == "aws-managed"
    error_message = "audit_log_encryption is aws-managed: the customer-managed key (step 1.4 decision 8, option B) is built only once the operator chooses it."
  }
}

variable "bottlerocket_release_version" {
  description = "The pinned Bottlerocket AMI release of the managed node group when node_os is BOTTLEROCKET (<version>-<commit>; Bottlerocket v1.72.0, commit 6924331, the latest release on 2026-12-29). Confirmed against `aws ssm get-parameter --name /aws/service/bottlerocket/aws-k8s-1.37/x86_64/latest/image_version` when the root module is built."
  type        = string
  default     = "1.72.0-6924331"

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+-[0-9a-f]{7,8}$", var.bottlerocket_release_version))
    error_message = "bottlerocket_release_version has the form <major>.<minor>.<patch>-<short commit>."
  }
}

variable "node_os" {
  description = "The managed node group's operating system: BOTTLEROCKET (decision 5 of the step 0.2 spec, answered B: Bottlerocket, pending a spike at the start of step 1.4) or AL2023, the documented fallback if the spike fails."
  type        = string
  default     = "BOTTLEROCKET"

  validation {
    condition     = contains(["AL2023", "BOTTLEROCKET"], var.node_os)
    error_message = "node_os is AL2023 or BOTTLEROCKET."
  }
}

variable "node_role_ssm_managed_instance_core" {
  description = "Whether the node role carries AmazonSSMManagedInstanceCore. No default: decision 3 of the step 1.5 spec (the same answer applies to Karpenter's node role), answered 2026-12-29, recording pending; the root module sets it."
  type        = bool
}

variable "node_instance_types" {
  description = "The managed node group's instance types."
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_count" {
  description = "The managed node group's node count; the group may grow by one during an update."
  type        = number
  default     = 2

  validation {
    condition     = var.node_count >= 2
    error_message = "The system node group has at least two nodes."
  }
}

variable "node_volume_size" {
  description = "The size in GiB of each node's container volume (AL2023's root volume, Bottlerocket's data volume)."
  type        = number
  default     = 20
}

variable "pod_pids_limit" {
  description = "The kubelet's per-pod PID limit (the Kubernetes threat-model coverage), the same as on premises."
  type        = number
  default     = 4096
}

variable "eviction_hard" {
  description = "The kubelet's hard eviction thresholds (the Kubernetes threat-model coverage), the same as on premises."
  type        = map(string)
  default = {
    "memory.available"  = "300Mi"
    "nodefs.available"  = "10%"
    "nodefs.inodesFree" = "5%"
    "imagefs.available" = "15%"
  }
}

variable "addon_versions" {
  description = "The pinned EKS add-on versions. The defaults are AWS's latest for Kubernetes 1.37, read on 2026-12-29 from the add-ons' pages; the Pod Identity agent and the EBS CSI driver have no default, since AWS publishes their versions only through `aws eks describe-addon-versions`, read when the root module is built."
  type = object({
    vpc_cni            = optional(string, "v1.23.2-eksbuild.12")
    coredns            = optional(string, "v1.14.7-eksbuild.35")
    kube_proxy         = optional(string, "v1.37.0-eksbuild.51")
    pod_identity_agent = string
    ebs_csi_driver     = string
  })

  validation {
    condition     = tonumber(split(".", trimprefix(split("-", var.addon_versions.vpc_cni)[0], "v"))[1]) >= 16
    error_message = "The VPC CNI is at least v1.16 (Pod Identity needs v1.15.5, AL2023 v1.16.2)."
  }
}

variable "cilium_version" {
  description = "The Cilium Helm chart version (the latest stable release on 2026-12-29)."
  type        = string
  default     = "1.20.6"
}

variable "wireguard_enabled" {
  description = "PENDING the operator, decision 9 of the step 1.4 spec (cryptography); the default is pending, recommendation A, subject to the spike. Whether Cilium encrypts traffic between nodes with WireGuard."
  type        = bool
  default     = true
}

variable "view_principal_arns" {
  description = "IAM roles mapped to AmazonEKSViewPolicy at cluster scope: the view permission set's role (identity and access)."
  type        = list(string)
  default     = []
}

variable "edit_principal_arns" {
  description = "IAM roles mapped to AmazonEKSEditPolicy at cluster scope: the edit permission set's role (identity and access)."
  type        = list(string)
  default     = []
}

variable "cluster_admin_principal_arns" {
  description = "IAM roles mapped to AmazonEKSClusterAdminPolicy at cluster scope: the cluster-admin permission set's role and the CI apply role (step 1.4 spec, \"Access entries\")."
  type        = list(string)

  validation {
    condition     = length(var.cluster_admin_principal_arns) > 0
    error_message = "At least one cluster-admin principal is needed, since the creator's admin access is off."
  }

  validation {
    condition     = length(distinct(concat(var.view_principal_arns, var.edit_principal_arns, var.cluster_admin_principal_arns))) == length(concat(var.view_principal_arns, var.edit_principal_arns, var.cluster_admin_principal_arns))
    error_message = "A principal has one access level: it appears in only one of view_principal_arns, edit_principal_arns and cluster_admin_principal_arns."
  }
}

variable "log_archive_bucket_arn" {
  description = "The Log Archive account's Kubernetes audit bucket (envs/security, k8s-audit.tf), whose policy admits this module's Firehose role under the prefix rl-<site>/."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:s3:::[a-z0-9.-]+$", var.log_archive_bucket_arn))
    error_message = "log_archive_bucket_arn is an S3 bucket ARN."
  }
}

variable "audit_expected_users" {
  description = "More Kubernetes usernames, wildcards allowed, expected to create workloads or change admission webhooks: the CI apply role's session (arn:aws:sts::*:assumed-role/<role>/*), which installs Cilium and Karpenter."
  type        = list(string)
  default     = []
}

variable "audit_metric_namespace" {
  description = "The CloudWatch metric namespace of the audit-log metric filters."
  type        = string
  default     = "RussetLeaf/EKSAudit"
}

variable "alarm_topic_arns" {
  description = "The SNS topics the persistence alarms notify: the alerting module's security topic (step 1.7)."
  type        = list(string)
}

variable "tags" {
  description = "Tags for every resource that takes them."
  type        = map(string)
  default     = {}
}
