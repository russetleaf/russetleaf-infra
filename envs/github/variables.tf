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
