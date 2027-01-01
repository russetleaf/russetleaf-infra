# The elasticache-valkey module's inputs (Phase 3 step 1.6 spec).

variable "name" {
  description = "The replication group's and its subnet group's name: `rl-<site>-<purpose>`, the site scope (naming standard; step 1.6 spec decision 1, decided 2026-12-29: A)."
  type        = string
  default     = "rl-aws-valkey"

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

# The key at rest: the RDS key, step 1.6 spec decision 6 (decided 2026-12-29: B); its
# policy lets ElastiCache use it through kms:ViaService (modules/cloudfront-edge)
variable "kms_key_arn" {
  description = "The ARN of the customer-managed key `alias/rl-aws-rds` from `envs/aws-edge` (step 1.2, with prevent_destroy), for encryption at rest: the key that protects the database also protects the cache's copies of its rows (step 1.6 spec decision 6, decided 2026-12-29: B)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:kms:", var.kms_key_arn))
    error_message = "kms_key_arn is a KMS key ARN: the RDS key alias/rl-aws-rds (decision 6), never null, which would fall back to ElastiCache's AWS-owned key."
  }
}

# The token's secret: the demo stack's secrets key, step 1.6 spec decision 7
# (decided 2026-12-29: B)
variable "secrets_kms_key_arn" {
  description = "The ARN of the customer-managed key `alias/rl-aws-secrets` from `envs/aws-edge`, for the AUTH token's secret, which only External Secrets' role decrypts (step 1.6 spec decision 7, decided 2026-12-29: B)."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:kms:", var.secrets_kms_key_arn))
    error_message = "secrets_kms_key_arn is a KMS key ARN: alias/rl-aws-secrets (decision 7), never null, which would fall back to aws/secretsmanager."
  }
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
