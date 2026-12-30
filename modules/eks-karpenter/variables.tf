variable "site" {
  description = "The site's code, the scope of the roles, policies, instance profile, queue and rules: rl-<site>-karpenter-<purpose> (naming standard)."
  type        = string
  default     = "aws"

  validation {
    condition     = can(regex("^[a-z0-9]+$", var.site))
    error_message = "The site code is lowercase letters and digits only."
  }
}

variable "cluster_name" {
  description = "The EKS cluster's name, from modules/eks-cluster: the tag conditions of the controller policy, the access entry and the Pod Identity association."
  type        = string
}

variable "organization_id" {
  description = "The AWS Organization's ID, the aws:SourceOrgId condition in the controller role's trust. Supplied by the root module, never committed."
  type        = string

  validation {
    condition     = can(regex("^o-[a-z0-9]{10,32}$", var.organization_id))
    error_message = "The Organization ID has the form o-<10 to 32 lowercase letters or digits>."
  }
}

variable "karpenter_version" {
  description = "The Karpenter version whose reference policy the controller's permissions copy (the latest release on 2026-12-29); a change of version rechecks the policy against that version's reference."
  type        = string
  default     = "1.16.0"
}

variable "node_role_ssm_managed_instance_core" {
  description = "Whether the node role carries AmazonSSMManagedInstanceCore. Off by default: step 1.5 decision 3, answered A 2026-12-29 (record pending the operator's PR, docs branch agent/p3-1.5-d3-ssm-decided); the policy stays off Karpenter's node role."
  type        = bool
  default     = false
}

variable "pod_identity_trust_session_tags" {
  description = "Decision 6 of the step 1.4 spec, decided 2026-12-29: A, the default, built in russetleaf-infra #151, which removes this input, since the spec builds the conditions with no input to turn them off; until that stack is merged, this branch's input still accepts false. Whether the controller role's trust also requires the session tags eks-cluster-name (the cluster), kubernetes-namespace (kube-system) and kubernetes-service-account (karpenter) (true, A), or trusts by aws:SourceOrgId only (false, B)."
  type        = bool
  default     = true
}

variable "controller_instance_profile_write" {
  description = "PENDING the operator, decision 4 of the step 1.5 spec; the default is the recommendation, A. Whether the controller keeps the reference policy's instance-profile write statements (true, B) or only iam:GetInstanceProfile and iam:ListInstanceProfiles, since the EC2NodeClass names the pre-made instance profile (false, A)."
  type        = bool
  default     = false
}

variable "node_ami_family" {
  description = "The AMI family of the nodes Karpenter launches, for step 2.3's EC2NodeClass: Bottlerocket (step 0.2 decision 5, answered B, pending the step 1.4 spike) or AL2023, the fallback."
  type        = string
  default     = "Bottlerocket"

  validation {
    condition     = contains(["Bottlerocket", "AL2023"], var.node_ami_family)
    error_message = "node_ami_family is Bottlerocket or AL2023."
  }
}

variable "interruption_events" {
  description = "The events EventBridge sends to the interruption queue, one rule each. The default is decision 2 of the step 1.5 spec (A, decided 2026-12-29): Karpenter's documented events, with no rebalance rule; instance status check failures need no rule (ec2:DescribeInstanceStatus). Known keys: spot-interruption, scheduled-change, instance-state, rebalance, capacity-reservation-interruption."
  type        = set(string)
  default     = ["spot-interruption", "scheduled-change", "instance-state"]

  validation {
    condition = length(var.interruption_events) > 0 && alltrue([
      for e in var.interruption_events :
      contains(["spot-interruption", "scheduled-change", "instance-state", "rebalance", "capacity-reservation-interruption"], e)
    ])
    error_message = "interruption_events lists at least one of spot-interruption, scheduled-change, instance-state, rebalance and capacity-reservation-interruption."
  }
}

variable "tags" {
  description = "Tags for every resource that takes them."
  type        = map(string)
  default     = {}
}
