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

variable "alternate_contact" {
  description = "The person named as every account's Billing, Operations and Security contact: name, title and phone number; kept out of Git, in org.tfvars."
  type = object({
    name         = string
    title        = string
    phone_number = string
  })

  # AWS's limits: a name of 1 to 64 characters, a title of 1 to 50, and a phone number
  # of up to 25 digits, spaces and "+-()" (PutAlternateContact)
  validation {
    condition = (
      length(var.alternate_contact.name) >= 1 && length(var.alternate_contact.name) <= 64 &&
      length(var.alternate_contact.title) >= 1 && length(var.alternate_contact.title) <= 50 &&
      can(regex("^[0-9 ()+-]{1,25}$", var.alternate_contact.phone_number))
    )
    error_message = "The contact needs a name of 1 to 64 characters, a title of 1 to 50, and a phone number of up to 25 digits, spaces and \"+-()\"."
  }
}

variable "account_emails" {
  description = "Each member account's root email, a Google group named by its address; kept out of Git, in org.tfvars."
  type        = map(string)

  # All six member accounts' addresses, one for each account in accounts.tf
  validation {
    condition = toset(keys(var.account_emails)) == toset([
      "russetleaf-backup", "russetleaf-log-archive", "russetleaf-shared-services",
      "russetleaf-onprem", "russetleaf-policy-test", "russetleaf-security-tooling",
    ])
    error_message = "account_emails needs exactly one address for each of the six member accounts."
  }

  validation {
    condition     = alltrue([for email in values(var.account_emails) : can(regex("^[a-z0-9-]+@[a-z0-9.-]+$", email))])
    error_message = "Each root email is a plain lower-case address."
  }
}

variable "slack_team_id" {
  description = "The Slack workspace's ID (T…), the only one the chat applications policy allows; empty until the workspace is authorized for Amazon Q Developer (step 2.1b), and the policy is created only once it is set."
  type        = string
  default     = ""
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
