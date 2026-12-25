variable "state_passphrase" {
  description = "Encrypts the state and saved plans (ADR 1054), and is written once into the passphrase secret: the Bitwarden item \"OpenTofu russetleaf - state passphrase\", passed as TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 64
    error_message = "The state passphrase is the 64-character one from Bitwarden."
  }
}

variable "account_ids" {
  description = "The member accounts' IDs by account code (shared, onprem, security, logs, backup, policytest); kept out of Git, in bootstrap.tfvars."
  type        = map(string)

  validation {
    condition = alltrue([for code in ["shared", "onprem", "security", "logs", "backup", "policytest"] :
    can(regex("^[0-9]{12}$", lookup(var.account_ids, code, "")))])
    error_message = "account_ids needs a 12-digit ID for each of shared, onprem, security, logs, backup and policytest."
  }
}

variable "state_passphrase_previous" {
  description = "The previous state passphrase, during a rotation only (the OpenTofu state runbook, Part 4); no default, so a passphrase that failed to load stops the run."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase_previous) >= 64
    error_message = "state_passphrase_previous must be the previous 64-character passphrase."
  }
}
