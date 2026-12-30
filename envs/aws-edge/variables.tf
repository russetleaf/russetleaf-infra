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
  description = "russetleaf-aws's account ID; kept out of Git, in aws-edge.auto.tfvars (aws-edge.auto.tfvars.example), or in CI's variables."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "An AWS account ID is 12 digits."
  }
}

variable "cloudflare_zone_id" {
  description = "The russetleaf.dev zone's Cloudflare ID, which receives the NS and DS records: not secret, but kept out of the repo, with envs/onprem's copy in the Zone ID field of its Cloudflare API token's Bitwarden item."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{32}$", var.cloudflare_zone_id))
    error_message = "cloudflare_zone_id must be the zone's 32-character hexadecimal ID."
  }
}

variable "key_administrator_arns" {
  description = "The key custodians, who administer the DNSSEC, RDS, backup and secrets keys but never use them: IAM roles or users of russetleaf-aws, never the account root (ADR 1043). PENDING the operator: step 1.2 decision 7; the spec recommends B, the apply role rl-aws-github-edge-apply and the operator's IAM Identity Center admin role. No default, since the ARNs hold the account ID, which stays out of Git."
  type        = list(string)

  validation {
    condition = length(var.key_administrator_arns) > 0 && alltrue([
      for a in var.key_administrator_arns :
      can(regex("^arn:aws:iam::[0-9]{12}:(role|user)/", a)) && !endswith(a, ":root")
    ])
    error_message = "key_administrator_arns must name at least one IAM role or user ARN, and never the account root (:root)."
  }
}

# PENDING the operator: step 1.2 decision 9. The default is the spec's recommendation,
# A: no expiry rule on the Loki bucket (only the module's abort of incomplete multipart
# uploads), with Loki's compactor keeping 14 days (step 2.4's overlay). B is 14, the
# plan as written; C is 30, a backstop longer than the compactor's retention.
variable "loki_expiration_days" {
  description = "PENDING the operator (step 1.2 decision 9): days after which the Loki bucket expires every object; null, the spec's recommendation A, sets no expiry rule and leaves deletion to Loki's compactor."
  type        = number
  default     = null

  validation {
    condition     = var.loki_expiration_days == null || try(var.loki_expiration_days >= 14, false)
    error_message = "loki_expiration_days must be null (no expiry) or at least 14, Loki's retention (Grafana: a lifecycle policy must be longer than the retention period)."
  }
}

# The backup key's users (ADR 1043: "The key policy lets only the backup role (write),
# the restore and staging-data Jobs (read) and S3 replication use it"). Their roles are
# built by later steps (the dump at demo-down, the seed and restore Jobs), which add
# their ARNs here; until then the key has no user
variable "db_backup_writer_arns" {
  description = "The IAM roles that write the database dumps at demo-down (kms:GenerateDataKey and kms:Decrypt through S3, as a multipart upload needs); empty until the step that builds them."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for a in var.db_backup_writer_arns :
      can(regex("^arn:aws:iam::[0-9]{12}:role/", a))
    ])
    error_message = "db_backup_writer_arns must name IAM roles only, never the account root."
  }
}

variable "db_backup_reader_arns" {
  description = "The IAM roles that read the database dumps to restore them (kms:Decrypt through S3); empty until the step that builds them."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for a in var.db_backup_reader_arns :
      can(regex("^arn:aws:iam::[0-9]{12}:role/", a))
    ])
    error_message = "db_backup_reader_arns must name IAM roles only, never the account root."
  }
}

# The secrets key's users (step 1.6 decision 7: B). They are demo-stack roles, named
# here before they exist, and matched by aws:PrincipalArn (secrets_key.tf)
variable "secrets_key_reader_role_names" {
  description = "The roles that decrypt the demo stack's secrets, through Secrets Manager only: External Secrets (step 1.7), the RDS Proxy (step 1.6) and the db-setup Job (step 1.7)."
  type        = list(string)
  default     = ["rl-aws-external-secrets-read", "rl-aws-rds-proxy-wordpress", "rl-aws-db-setup-secrets"]

  validation {
    condition     = alltrue([for n in var.secrets_key_reader_role_names : can(regex("^rl-aws-[a-z0-9-]+$", n))])
    error_message = "secrets_key_reader_role_names must be role names rl-aws-<who uses it>-<purpose> (naming standard)."
  }
}

variable "secrets_key_writer_role_names" {
  description = "The roles that create and write the demo stack's secrets through Secrets Manager: the demo apply role (step 1.1)."
  type        = list(string)
  default     = ["rl-aws-github-demo-apply"]

  validation {
    condition     = length(var.secrets_key_writer_role_names) > 0 && alltrue([for n in var.secrets_key_writer_role_names : can(regex("^rl-aws-[a-z0-9-]+$", n))])
    error_message = "secrets_key_writer_role_names must name at least one role rl-aws-<who uses it>-<purpose> (naming standard)."
  }
}

variable "secrets_key_extra_writer_arns" {
  description = "Other roles that write the demo stack's secrets, by full ARN, such as the IAM Identity Center role that sets the hand-set values (its path is aws-reserved/sso.amazonaws.com/; PENDING step 1.6's RDS IAM spike decision 2); kept out of Git with the account ID."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for a in var.secrets_key_extra_writer_arns :
      can(regex("^arn:aws:iam::[0-9]{12}:role/", a))
    ])
    error_message = "secrets_key_extra_writer_arns must name IAM roles only, never the account root."
  }
}
