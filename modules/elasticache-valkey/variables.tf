# The elasticache-valkey module's inputs (Phase 3 step 1.6 spec).

# Pending the operator, decision 1 (project review finding 14l): option A gives
# "rl-aws-valkey", option B "rl-use1-valkey"
variable "name" {
  description = "The replication group's and its subnet group's name. Pending the operator: step 1.6 spec decision 1 (option A, recommended, gives `rl-aws-valkey`)."
  type        = string

  validation {
    condition     = can(regex("^[a-z]([a-z0-9]|-[a-z0-9])*$", var.name)) && length(var.name) <= 40
    error_message = "The name must be 1 to 40 lower-case letters, numbers or hyphens, start with a letter, not end with a hyphen and have no two consecutive hyphens (ElastiCache's replication group ID limits)."
  }
}

variable "engine_version" {
  description = "The Valkey engine version. Read the latest with `aws elasticache describe-cache-engine-versions --engine valkey` when the root module is built."
  type        = string
}

variable "node_type" {
  description = "The node type: `cache.t4g.small` in the Phase 3 design's cost table."
  type        = string
  default     = "cache.t4g.small"
}

# Pending the operator (cryptography): the spec sets TLS in transit and says nothing
# of the key at rest; null uses ElastiCache's AWS-owned key
variable "kms_key_arn" {
  description = "The customer-managed key for encryption at rest, or null for ElastiCache's AWS-owned key. No default: the spec does not choose, so the choice is brought to the operator with the root module."
  type        = string
  nullable    = true
}

variable "vpc_id" {
  description = "The demo VPC's ID (`modules/network`, step 1.3)."
  type        = string
}

variable "private_subnet_ids" {
  description = "The private subnets (`modules/network`), in at least two Availability Zones for Multi-AZ."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "Multi-AZ needs subnets in at least two Availability Zones."
  }
}

variable "client_security_group_ids" {
  description = "The security groups allowed to reach Valkey on 6379: the EKS cluster's security group (step 1.4)."
  type        = list(string)
}

variable "region_site_code" {
  description = "The Region site code that the security group's name takes (naming standard)."
  type        = string
  default     = "use1"
}

variable "site" {
  description = "The site code that the secret's name takes (naming standard)."
  type        = string
  default     = "aws"
}

variable "tags" {
  description = "Tags added to every resource that takes them, beyond the provider's default tags."
  type        = map(string)
  default     = {}
}
