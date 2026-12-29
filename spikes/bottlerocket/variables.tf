variable "state_passphrase" {
  description = "The passphrase for the state and plan encryption (Bitwarden: OpenTofu russetleaf - state passphrase)."
  type        = string
  sensitive   = true
}

variable "aws_account_id" {
  description = "The russetleaf-aws account's ID, passed as TF_VAR_aws_account_id from aws sts get-caller-identity at plan time, never committed."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id is a 12-digit AWS account ID."
  }
}

variable "aws_profile" {
  description = "The AWS CLI profile for russetleaf-aws (the naming standard's admin profile)."
  type        = string
  default     = "rl-aws-admin"
}

variable "organization_id" {
  description = "The Organization's ID, for aws:SourceOrgId in the Pod Identity role's trust; passed as TF_VAR_organization_id from aws organizations describe-organization at plan time, never committed."
  type        = string

  validation {
    condition     = can(regex("^o-[a-z0-9]{10,32}$", var.organization_id))
    error_message = "organization_id has the form o-<10 to 32 lowercase letters and digits>."
  }
}

variable "public_access_cidrs" {
  description = "The addresses allowed to reach the cluster's public API endpoint: the main network's /32 only, passed as TF_VAR_public_access_cidrs at plan time and never committed (the step 1.4 spec, \"Endpoint\")."
  type        = list(string)

  validation {
    condition = length(var.public_access_cidrs) > 0 && alltrue([
      for c in var.public_access_cidrs : can(cidrhost(c, 0)) && endswith(c, "/32")
    ])
    error_message = "public_access_cidrs holds one or more /32 addresses; 0.0.0.0/0 and wider ranges are refused."
  }
}

variable "kubernetes_version" {
  description = "The cluster's Kubernetes minor version, as the step 1.4 spec sets (1.37, the latest in standard support on 2026-12-29)."
  type        = string
  default     = "1.37"
}

variable "bottlerocket_release_version" {
  description = "The pinned Bottlerocket AMI release (<version>-<short commit>): v1.72.0, commit 6924331, the latest release on 2026-12-29. The guide checks it against /aws/service/bottlerocket/aws-k8s-<version>/x86_64/latest/image_version before the apply."
  type        = string
  default     = "1.72.0-6924331"

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+-[0-9a-f]{7,8}$", var.bottlerocket_release_version))
    error_message = "bottlerocket_release_version has the form <major>.<minor>.<patch>-<short commit>."
  }
}

variable "node_count" {
  description = "The number of t3.medium nodes. Two, so cilium connectivity test runs its tests between nodes and the WireGuard check of the step 1.4 spec's decision 9 (option A) has a peer to show."
  type        = number
  default     = 2

  validation {
    condition     = var.node_count >= 1 && var.node_count <= 3
    error_message = "node_count is 1 to 3 (the vCPU quota and the spike's cost)."
  }
}

variable "pod_pids_limit" {
  description = "The kubelet's per-pod PID limit (ADR 1034), the same as modules/eks-cluster and on premises."
  type        = number
  default     = 4096
}

variable "eviction_hard" {
  description = "The kubelet's hard eviction thresholds (ADR 1034), the same as modules/eks-cluster and on premises."
  type        = map(string)
  default = {
    "memory.available"  = "300Mi"
    "nodefs.available"  = "10%"
    "nodefs.inodesFree" = "5%"
    "imagefs.available" = "15%"
  }
}

variable "addon_versions" {
  description = "The EKS add-on versions. null takes EKS's default version for the cluster's Kubernetes version; the guide records the versions installed (the output addon_versions) in the spike's result."
  type = object({
    vpc_cni            = optional(string)
    kube_proxy         = optional(string)
    coredns            = optional(string)
    pod_identity_agent = optional(string)
  })
  default = {}
}

variable "cilium_version" {
  description = "The Cilium Helm chart version, the same as modules/eks-cluster (the latest stable release on 2026-12-29)."
  type        = string
  default     = "1.20.6"
}

variable "wireguard_enabled" {
  description = "Whether Cilium encrypts traffic between the nodes with WireGuard. On, so the spike shows whether it works in chaining mode (the step 1.4 spec's decision 9, pending the operator)."
  type        = bool
  default     = true
}
