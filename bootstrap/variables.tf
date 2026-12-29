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
  description = "The member accounts' IDs by account code (shared, onprem, security, logs, backup, policytest, aws); kept out of Git, in bootstrap.tfvars."
  type        = map(string)

  validation {
    condition = alltrue([for code in ["shared", "onprem", "security", "logs", "backup", "policytest", "aws"] :
    can(regex("^[0-9]{12}$", lookup(var.account_ids, code, "")))])
    error_message = "account_ids needs a 12-digit ID for each of shared, onprem, security, logs, backup, policytest and aws."
  }
}
