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
  description = "Every account's ID by account code (mgmt, shared, onprem, security, logs, backup, policytest, aws); kept out of Git, in security.tfvars."
  type        = map(string)

  validation {
    condition = alltrue([for code in ["mgmt", "shared", "onprem", "security", "logs", "backup", "policytest", "aws"] :
    can(regex("^[0-9]{12}$", lookup(var.account_ids, code, "")))])
    error_message = "account_ids needs a 12-digit ID for each of mgmt, shared, onprem, security, logs, backup, policytest and aws."
  }
}
