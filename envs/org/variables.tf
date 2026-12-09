variable "state_passphrase" {
  description = "Encrypts the state and saved plans (ADR 1054): the Bitwarden item \"OpenTofu russetleaf - state passphrase\", passed as TF_VAR_state_passphrase."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 64
    error_message = "The state passphrase is the 64-character one from Bitwarden."
  }
}

variable "management_account_id" {
  description = "The management account's ID; kept out of Git, in org.tfvars."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.management_account_id))
    error_message = "An AWS account ID is 12 digits."
  }
}

variable "operator" {
  description = "The operator's IAM Identity Center user: the Workspace address is the user name and email; kept out of Git, in org.tfvars."
  type = object({
    user_name    = string
    display_name = string
    given_name   = string
    family_name  = string
  })
}

variable "budget_alert_email" {
  description = "Where the consolidated budget's alerts and the cost anomaly alerts go: the management account's group address; kept out of Git, in org.tfvars."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+@[a-z0-9.-]+$", var.budget_alert_email))
    error_message = "The budget alert address is a plain lower-case address."
  }
}
