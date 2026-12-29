variable "state_passphrase" {
  description = "The passphrase for the state and plan encryption, read by CI from Secrets Manager (rl/org/opentofu/state-passphrase)."
  type        = string
  sensitive   = true
}

variable "github_app" {
  description = "The GitHub App OpenTofu signs in as: the JSON of rl/org/github/opentofu-read-app (plans) or rl/org/github/opentofu-app (applies), read by CI from Secrets Manager."
  type = object({
    app_id          = string
    installation_id = string
    private_key     = string
  })
  sensitive = true
  # Ephemeral: kept out of the saved plan and the state, so the apply can sign in as the
  # write app with the plan made by the read app; a saved plan otherwise refuses a
  # different value ("Mismatch between input and plan variable value", 2026-12-25)
  ephemeral = true
}

variable "agent_push_app_id" {
  description = "The App ID of the GitHub App russetleaf-agent-push (the agent push credential spec in russetleaf-docs, decision 1), shown under App ID on the App's settings page once the operator creates it; not a secret. CI sets it from the repository's Actions variable AGENT_PUSH_APP_ID. No default: no plan of envs/github runs until the App exists and the variable is set."
  type        = number
  nullable    = false

  validation {
    condition     = var.agent_push_app_id > 0
    error_message = "agent_push_app_id must be the App's numeric App ID."
  }
}
