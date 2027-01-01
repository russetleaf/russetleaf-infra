variable "state_passphrase" {
  description = "Encrypts the state and saved plans (ADR 1054): read from Secrets Manager by .envrc into TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 64
    error_message = "The state passphrase is the 64-character one from Secrets Manager."
  }
}

variable "account_ids" {
  description = "Every account's ID by account code (mgmt, shared, onprem, security, logs, backup, policytest); kept out of Git, in security.tfvars."
  type        = map(string)

  validation {
    condition = alltrue([for code in ["mgmt", "shared", "onprem", "security", "logs", "backup", "policytest"] :
    can(regex("^[0-9]{12}$", lookup(var.account_ids, code, "")))])
    error_message = "account_ids needs a 12-digit ID for each of mgmt, shared, onprem, security, logs, backup and policytest."
  }
}

variable "onprem_media_distribution_id" {
  description = "The on-premises media distribution's ID (envs/onprem's output media_distribution_id, step 5.2), whose CloudFront.4, .5 and .17 findings are suppressed (decision 7A); null until that distribution exists. Kept in security.tfvars (ignored by Git) with the account IDs."
  type        = string
  default     = null

  validation {
    condition     = var.onprem_media_distribution_id == null || can(regex("^E[A-Z0-9]+$", var.onprem_media_distribution_id))
    error_message = "onprem_media_distribution_id is a CloudFront distribution ID, such as E2QWRUHAPOMQZL."
  }
}
