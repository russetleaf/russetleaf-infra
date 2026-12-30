# The rds-mariadb module's inputs (Phase 3 step 1.6 spec). The inputs that wait for
# the operator have no default, so no root can use the module before they are
# answered: the proxy's authentication to the database (decision 2) and GuardDuty
# RDS Protection (decision 3). The names follow decision 1, answered A on
# 2026-12-29 (project review finding 14l).

variable "name" {
  description = "The name of the DB instance, its proxy, subnet group and parameter group: `rl-<site>-<purpose>`, the site scope (naming standard; step 1.6 spec decision 1, decided 2026-12-29: A)."
  type        = string
  default     = "rl-aws-wordpress"

  validation {
    condition     = can(regex("^[a-z]([a-z0-9]|-[a-z0-9])*$", var.name)) && length(var.name) <= 63
    error_message = "The name must be 1 to 63 lower-case letters, numbers or hyphens, start with a letter, not end with a hyphen and have no two consecutive hyphens (RDS's DBInstanceIdentifier limits)."
  }
}

variable "final_snapshot_prefix" {
  description = "The final snapshots' names before their time: `<instance>-final`, so a snapshot is `<instance>-final-<yyyymmddthhmmssz>` in lower case (naming standard; step 1.6 spec decision 1, decided 2026-12-29: A); the restore logic finds the newest snapshot by this pattern. The time, in UTC, is when the instance was created (`plantimestamp()` at that apply, the demo's start), not when it was destroyed; one instance and one final snapshot per demo keep the names in the order taken."
  type        = string
  default     = "rl-aws-wordpress-final"

  validation {
    condition     = can(regex("^[a-z]([a-z0-9]|-[a-z0-9])*$", var.final_snapshot_prefix)) && length(var.final_snapshot_prefix) <= 200
    error_message = "The prefix must be lower-case letters, numbers or hyphens, start with a letter, not end with a hyphen and have no two consecutive hyphens (RDS's DBSnapshotIdentifier limits)."
  }
}

# Step 1.6 decision 2, decided 2026-12-29: A. The spike tests end-to-end IAM;
# "IAM_AUTH" if it passes, "SECRETS" (the fallback) only if it fails
variable "proxy_auth_scheme" {
  description = "How the proxy logs in to the database: `IAM_AUTH` (end-to-end IAM; no `wordpress` secret, and IAM database authentication on the instance) or `SECRETS` (the `wordpress` secret, its password set from an ephemeral value through a write-only argument). Clients log in to the proxy with IAM tokens over TLS either way. Step 1.6 spec decision 2, decided 2026-12-29: A: `IAM_AUTH` once the spike's end-to-end IAM test passes; `SECRETS` only if it fails. No default until the spike's result is known."
  type        = string

  validation {
    condition     = contains(["IAM_AUTH", "SECRETS"], var.proxy_auth_scheme)
    error_message = "proxy_auth_scheme is IAM_AUTH or SECRETS."
  }
}

# Step 1.6 decision 3, decided 2026-12-29: A (RDS Protection's login monitoring on,
# organization-wide, in us-east-1 and us-west-2). The setting itself is the organization policy
# GuardDutyProtectionPlans (envs/security/policies/guardduty-protection-plans.json,
# key rds_login_events); the module only refuses an engine version that RDS
# Protection's login monitoring does not cover when it is on
variable "guardduty_rds_login_monitoring" {
  description = "Whether GuardDuty RDS Protection monitors the instance's logins, as set in `envs/security`. When true, the engine version must be 11.4.10 or later, the first 11.4 release GuardDuty supports. Step 1.6 spec decision 3, decided 2026-12-29: A (login monitoring on)."
  type        = bool
}

variable "engine_version" {
  description = "The MariaDB engine version: the on-premises major version, 11.4. Confirm the latest 11.4 release with `aws rds describe-db-engine-versions --engine mariadb` when the root module is built."
  type        = string
  default     = "11.4.10"

  validation {
    condition     = can(regex("^11\\.4\\.[0-9]+$", var.engine_version))
    error_message = "The engine is MariaDB 11.4, the on-premises major version (ADR 3007)."
  }
}

variable "instance_class" {
  description = "The DB instance class: `db.t4g.medium` in the Phase 3 design's cost table; the spike uses the smallest class."
  type        = string
  default     = "db.t4g.medium"
}

variable "multi_az" {
  description = "Whether the instance is Multi-AZ: true for the demo stack, false for the spike."
  type        = bool
  default     = true
}

variable "allocated_storage" {
  description = "The instance's gp3 storage, in GiB."
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "The limit of storage autoscaling, in GiB."
  type        = number
  default     = 100
}

variable "master_username" {
  description = "The master user's name; its password is generated, stored and rotated by RDS in Secrets Manager (`manage_master_user_password`)."
  type        = string
  default     = "dbadmin"
}

variable "app_username" {
  description = "The database user WordPress logs in as through the proxy."
  type        = string
  default     = "wordpress"
}

variable "kms_key_arn" {
  description = "The ARN of the customer-managed key `alias/rl-aws-rds` from `envs/aws-edge` (step 1.2, with prevent_destroy), for storage, snapshots and Database Insights, as the project's database encryption decision requires."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:kms:", var.kms_key_arn))
    error_message = "kms_key_arn is a KMS key ARN."
  }
}

# Step 1.6 spec decision 7 (decided 2026-12-29: B): every secret of the demo stack is
# under alias/rl-aws-secrets, the master user's secret that RDS manages included
variable "secrets_kms_key_arn" {
  description = "The ARN of the customer-managed key `alias/rl-aws-secrets` from `envs/aws-edge`, for the master user's secret that RDS manages (`master_user_secret_kms_key_id`) and the `wordpress` secret; the proxy's role gets `kms:Decrypt` on it through Secrets Manager (step 1.6 spec decision 7, decided 2026-12-29: B)."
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
  description = "The private subnets for the instance and the proxy (`modules/network`), in at least two Availability Zones."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "RDS and RDS Proxy need subnets in at least two Availability Zones."
  }
}

variable "client_security_group_ids" {
  description = "The security groups allowed to reach the proxy on 3306, and the instance on 3306 for the `db-setup` Job (spec decision 8): the EKS cluster's security group, which the pods' network interfaces use with the VPC CNI (step 1.4)."
  type        = list(string)
}

variable "secrets_manager_endpoint_security_group_id" {
  description = "Under `SECRETS`, the security group of the Secrets Manager interface endpoint (`modules/vpc-network` output `endpoint_security_group_id`), which the proxy reaches on 443 to read the `wordpress` secret; that group must admit 443 from the proxy (`modules/vpc-network`'s group admits 443 from the whole VPC range, so no rule from `proxy_security_group_id` is needed with it). Not used under `IAM_AUTH`."
  type        = string
  default     = null
}

variable "region_site_code" {
  description = "The Region site code that the security groups' names take (naming standard: a resource with no name of its own is `rl-<Region site code>-<purpose>`)."
  type        = string
  default     = "use1"
}

variable "site" {
  description = "The site code that the IAM role's and the secret's names take (naming standard)."
  type        = string
  default     = "aws"
}

variable "restore_from_final_snapshot" {
  description = "Whether a new instance is restored from the newest final snapshot that matches `final_snapshot_prefix`; with none, or false, it starts empty. False for the spike."
  type        = bool
  default     = true
}

variable "wordpress_secret_rotation_lambda_arn" {
  description = "Under `SECRETS`, the rotation function for the `wordpress` secret (alternating users, every 30 days, the plan's fallback); null builds no rotation. The function is not built by this module: it comes with the spike's result."
  type        = string
  default     = null
}

variable "log_retention_days" {
  description = "How long CloudWatch Logs keeps the instance's error and slow query logs."
  type        = number
  default     = 7
}

variable "tags" {
  description = "Tags added to every resource that takes them, beyond the provider's default tags."
  type        = map(string)
  default     = {}
}
