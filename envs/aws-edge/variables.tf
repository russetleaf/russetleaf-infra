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
  description = "The key custodians, who administer the DNSSEC, RDS and backup keys but never use them: IAM roles or users of russetleaf-aws, never the account root (ADR 1043)."
  type        = list(string)

  validation {
    condition = length(var.key_administrator_arns) > 0 && alltrue([
      for a in var.key_administrator_arns :
      can(regex("^arn:aws:iam::[0-9]{12}:(role|user)/", a)) && !endswith(a, ":root")
    ])
    error_message = "key_administrator_arns must name at least one IAM role or user ARN, and never the account root (:root)."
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
